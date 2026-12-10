// Over 150 lines: runLatticeScoreBatch(...) is one function; splitting its body would be a logic change.
import Foundation
import LatticeLib
import LocusKit
import PersistenceKit
import SubstrateTypes

public extension GeniusLocusKit {
    /// One bounded, opt-in review pass. Capture's deterministic FDC anchor is
    /// never changed here. Negative and unsupported attempts remain immutable
    /// attempt records, while complete scored results enter derivation acceptance.
    func runLatticeScoreBatch(_ handle: EstateHandle, scorer: any LatticeScorer,
                              catalog: LatticeLabelCatalog, policy: LatticeScorePolicy,
                              limit requestedLimit: Int = 32, now: Date, executionRequest: LocalExecutionRequest = .backgroundBatch) async throws -> LatticeScoreBatchReport {
        let limit = executionRequest == .foregroundSingleSource ? min(1, requestedLimit) : requestedLimit
        guard limit > 0, limit <= 32, !catalog.labels.isEmpty,
              catalog.catalogID == policy.catalogID,
              policy.qualityRanks[scorer.policyProfileID] != nil,
              policy.minimumScoreByProfile[scorer.policyProfileID] != nil else {
            throw LatticeScoreError.invalidPolicy
        }
        guard try await featurePreference(taskID: LatticeSuggestionAdapter.taskID, for: handle).enabled else {
            return .init(scanned: 0, scored: 0, negative: 0, deferred: 0)
        }
        let clock = EpochMillis.from(now)
        let checkpoints = try await factCheckpoints(handle)
        guard let lease = try checkpoints.acquireDrainLease(stream: DutyKind.latticeScore.streamID) else {
            return .init(scanned: 0, scored: 0, negative: 0, deferred: 0)
        }
        defer { lease.release() }
        try await refreshLatticeProviderRegistration(for: handle, scorer: scorer, now: clock)
        guard let storage = storages[handle] else { throw LatticeScoreError.unavailable }
        let estate = try estate(for: handle)
        let derivations = DerivationStore(storage: storage)
        let estateID = handle.estateUUID.uuidString.lowercased()
        var upgrades: [String: ProviderUpgradeTicket] = [:]
        var upgradeSources: [Drawer] = []
        for ticket in try await prepareProviderUpgradeBatch(handle, taskID: LatticeSuggestionAdapter.taskID, limit: limit, now: clock) {
            guard let source = try await estate.getDrawers(ids: [ticket.workKey.sourceRevision.sourceID]).first,
                  LatticeSuggestionAdapter.workKey(sourceRevision: LatticeSuggestionAdapter.sourceRevision(estateID: estateID, source: source), policy: policy) == ticket.workKey else { continue }
            upgrades[source.id] = ticket; upgradeSources.append(source)
        }
        var cursor: String?; var scanned = 0; var worked = 0
        var scored = 0; var negative = 0; var deferred = 0; var waitingResource = 0; var waitingResourceReason: String?
        while scanned < 4_096 && worked < limit {
            let upgradePage = !upgradeSources.isEmpty
            let page: [Drawer]
            if upgradePage { page = upgradeSources } else { page = try await estate.activeDrawersAfter(id: cursor, limit: min(256, 4_096 - scanned)) }
            upgradeSources.removeAll()
            guard !page.isEmpty else { break }
            if !upgradePage { cursor = page.last?.id }
            for source in page {
                if worked >= limit { break }
                scanned += 1
                guard LatticeSuggestionAdapter.eligible(adjectiveBitmap: source.adjectiveBitmap,
                    tombstoned: source.tombstonedAt != nil), !source.content.isEmpty else { deferred += 1; continue }
                let revision = LatticeSuggestionAdapter.sourceRevision(estateID: estateID, source: source)
                let work = LatticeSuggestionAdapter.workKey(sourceRevision: revision, policy: policy)
                // A drawer whose udc code or parent id is not ASCII gives a
                // non-ASCII `contextRevision`, which no envelope may carry
                // that one source is deferred before the scorer runs,
                // instead of failing the envelope build and the whole pass.
                guard work.identifiersAreASCII else { deferred += 1; continue }
                let upgrade = upgrades[source.id]
                let upgradeContext: PreferredWorkerContext?
                if let upgrade { upgradeContext = try await providerUpgradeContext(upgrade, for: handle) } else { upgradeContext = nil }
                if upgrade != nil && upgradeContext == nil { continue }
                // A readable accepted result settles the source; an invalid
                // one does not, and the new result replaces it, on the
                // upgrade path too.
                let replacing: String?
                switch try await Self.acceptedStanding(work: work, source: source, derivations: derivations,
                                                       catalog: catalog, policy: policy) {
                case .invalid(let id): replacing = id
                case .readable where upgrade == nil: continue
                case .readable, .absent: replacing = nil
                }
                let workDigest = try work.digest()
                let prior = try await storage.rowStore.query(table: "derivation_results",
                    where: .eq(Column(table: "derivation_results", name: "work_key_digest"), .text(workDigest)),
                    orderBy: [], limit: nil, offset: nil)
                if upgrade == nil && prior.contains(where: { row in
                    if case let .text(outcome)? = row["outcome"] {
                        return outcome == DerivationOutcome.filteredNegative.rawValue || outcome == DerivationOutcome.unsupported.rawValue
                    }
                    return false
                }) { continue }
                worked += 1
                guard try await featurePreference(taskID: LatticeSuggestionAdapter.taskID, for: handle).enabled else {
                    deferred += 1; continue
                }
                let firstOwedAt: Int64
                if let upgrade { firstOwedAt = upgrade.firstOwedAt } else { firstOwedAt = try await workerFirstOwedAt(work: work, checkpoints: checkpoints, now: clock) }
                let coordination: PreferredWorkerContext?
                if upgrade != nil { coordination = upgradeContext } else { coordination = try await preferredWorkerContext(for: handle, taskID: LatticeSuggestionAdapter.taskID) }
                if let coordination {
                    guard coordination.configuration.language == catalog.language else { deferred += 1; continue }
                    let decision = try await coordination.admit(work: work, shapeIDs: [LatticeSuggestionAdapter.shapeID],
                        firstOwedAt: firstOwedAt, now: clock, packageID: scorer.packageID, recipeID: scorer.providerRecipeID, executionRequest: executionRequest)
                    guard decision.execution == .local else {
                        if decision.execution == .waitingResource { waitingResource += 1; waitingResourceReason = decision.reason }
                        deferred += 1; continue
                    }
                }
                let eligibility = try await localExecutionEligibility(for: handle, taskID: LatticeSuggestionAdapter.taskID, request: executionRequest)
                guard eligibility.runnable else { waitingResource += 1; waitingResourceReason = eligibility.reason; deferred += 1; continue }
                let score: LatticeScoreResult
                do {
                    score = try await scorer.score(request: .init(sourceRevision: try revision.digest(),
                    text: source.content, currentCode: source.udcCode, catalog: catalog,
                    keep: min(8, catalog.labels.count),
                    workBudget: min(catalog.labels.count, 32 * scorer.labelLimit)))
                } catch {
                    if let upgrade { try await finishProviderUpgrade(upgrade, for: handle, state: .rejected, now: clock) }
                    throw error
                }
                guard score.sourceRevision == (try revision.digest()),
                      score.catalogID == catalog.catalogID,
                      score.packageID == scorer.packageID,
                      score.providerRecipeID == scorer.providerRecipeID,
                      score.policyProfileID == scorer.policyProfileID else {
                    throw LatticeScoreError.invalidResult
                }
                // A preference can change while the provider is running.
                guard try await featurePreference(taskID: LatticeSuggestionAdapter.taskID, for: handle).enabled else {
                    deferred += 1; continue
                }
                if let current = try await preferredWorkerContext(for: handle, taskID: LatticeSuggestionAdapter.taskID) {
                    let decision = try await current.status(work: work, shapeIDs: [LatticeSuggestionAdapter.shapeID],
                        firstOwedAt: firstOwedAt, now: clock, executionRequest: executionRequest)
                    guard decision.execution == .local else {
                        if decision.execution == .waitingResource { waitingResource += 1; waitingResourceReason = decision.reason }
                        deferred += 1; continue
                    }
                }
                let approved = Self.validLatticeScore(score, catalog: catalog, policy: policy)
                let outcome = LatticeSuggestionAdapter.outcome(disposition: score.disposition,
                    acceptedScore: approved)
                if let upgrade, try await providerUpgradeContext(upgrade, for: handle) == nil { deferred += 1; continue }
                let complete = outcome == .completeWithResults
                let coverage = DerivationCoverage(requestedShapeIDs: [LatticeSuggestionAdapter.shapeID],
                    coveredRangesByShape: complete ? [LatticeSuggestionAdapter.shapeID: [
                        .init(start: 0, end: source.content.utf8.count)]] : [:], complete: complete,
                    reason: complete ? nil : score.disposition.rawValue)
                let bytes = complete ? try DerivationIdentity.canonicalData(score) : Data()
                // `contractVersion` stays 1: the kind carries the format version.
                let ref = DerivationArtifactRef(artifactID: LatticeSuggestionAdapter.artifactID,
                    kind: LatticeSuggestionAdapter.artifactKind, digest: DerivationIdentity.rawDigest(bytes), byteCount: bytes.count)
                let result = try DerivationResult(workKey: work, producerDeviceID: coordination?.configuration.localDeviceID ?? "local",
                    packageID: score.packageID, providerRecipeID: score.providerRecipeID,
                    qualityProfileID: score.policyProfileID, outcome: outcome, coverage: coverage,
                    artifactRefs: complete ? [ref] : [],
                    createdAt: EpochMillis.from(now))
                try await derivations.stage(result)
                guard complete else {
                    if let upgrade { try await finishProviderUpgrade(upgrade, for: handle, state: .rejected, now: clock) }
                    if outcome == .filteredNegative || outcome == .unsupported { negative += 1 }
                    else { deferred += 1 }
                    continue
                }
                try await derivations.stagePart(.init(resultID: result.resultID,
                    artifactID: ref.artifactID, partIndex: 0, bytes: bytes))
                let snapshot = DerivationSourceSnapshot(revision: revision, text: source.content)
                let prepared = try await derivations.prepare(resultID: result.resultID,
                    source: snapshot, policy: Self.derivationPolicy(policy),
                    validateArtifacts: { result, artifacts, source in
                        Self.validArtifact(result, artifacts: artifacts, source: source,
                            catalog: catalog, policy: policy)
                    })
                guard prepared.disposition == .ready, let acceptance = prepared.prepared else {
                    deferred += 1; continue
                }
                let disposition = try await storage.transaction(isolation: .serializable) { transaction in
                    let rows = transaction.rowStore
                    guard let row = try await rows.query(table: "drawers",
                        where: .eq(Column(table: "drawers", name: "id"), .text(source.id)), // id-binding: stored-row key
                        orderBy: [], limit: 1, offset: nil).first,
                          let current = LatticeSuggestionAdapter.sourceSnapshot(
                            estateID: estateID, sourceID: source.id, row: row) else {
                        return DerivationDisposition.stale
                    }
                    if let replacing {
                        return try await DerivationStore.commitReplacingInvalid(acceptance,
                            currentSource: current, rowStore: rows, invalidResultID: replacing)
                    }
                    return try await DerivationStore.commit(acceptance,
                        currentSource: current, rowStore: rows)
                }
                if let upgrade {
                    try await finishProviderUpgrade(upgrade, for: handle, state: disposition == .accepted ? .accepted : .rejected, now: clock)
                }
                if disposition == .accepted { scored += 1 } else { deferred += 1 }
            }
        }
        return .init(scanned: scanned, scored: scored, negative: negative, deferred: deferred, waitingResource: waitingResource, waitingResourceReason: waitingResourceReason)
    }
}
