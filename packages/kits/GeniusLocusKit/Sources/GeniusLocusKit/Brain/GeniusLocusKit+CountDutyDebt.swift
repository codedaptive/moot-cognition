// The census of one duty's debt: `countDutyDebt`, the count `dutyDebt`
// (DutyCensus.swift) takes when something that can change it was written.

import Foundation

public extension GeniusLocusKit {

    /// The census itself: count what this estate owes on `kind` now. Every
    /// answer is a query over the estate, so callers go through `dutyDebt`
    /// (DutyCensus.swift), which takes this count only when something that
    /// can change it was written. Zero when the duty's prerequisite (encoder
    /// provisioned, subject producer, extractor) is absent, and for fact
    /// extraction when `factExtractionPermitted(for:)` refuses. The facts
    /// backfill has no cheap count and is paid on demand; the retrain owes 1
    /// while the corpus owes a basis retrain (`basisRetrainOwed`).
    ///
    /// A failed count throws its census `DutyBatchStep` failure ("duty
    /// <wire name>: <step>: <error>"), as Rust's `count_duty_debt` does; the
    /// estate lookup, fact extraction's work status and the anomaly-sweep and
    /// chest-rebin counts throw their errors as they come. A close, or a
    /// close and reopen, during a scope-list count (wing lexicon, room
    /// topics) throws `estateNotOpen` and keeps no work list.
    func countDutyDebt(_ kind: DutyKind, in handle: EstateHandle, now: Date) async throws -> Int {
        let openGeneration = derivedRebuildGenerations[handle] // read before any await
        let estate = try estate(for: handle)
        switch kind {
        case .spanEncode:
            let provisioned = (try? await provisionedEmbeddingProvider(for: handle)) == Self.encoderProviderID
            guard provisioned, vectorStores[handle] != nil else { return 0 }
            // The duty pays drawers, then facts owed their two vectors, then
            // retired facts still holding vectors (GeniusLocusKit+reclaimRetiredFactVectors.swift),
            // and one unit when the container centroids are owed a fold.
            let spanDebt = try await DutyBatchStep.debtCount(kind).run {
                try await estate.countSpanIndexDebt()
                    + estate.countFactVectorDebt()
                    + estate.countRetiredFactVectorHolders()
            }
            var centroidDebt = false
            if spanRerankSources[handle] != nil {
                centroidDebt = try await DutyBatchStep.centroidDebt.run { try await containerCentroidsOwed(handle) }
            }
            return spanDebt + (centroidDebt ? 1 : 0)
        case .subjectBackfill:
            // The sweep's own debt: the producer's regeneration tiers, less the
            // drawers it refused. A count over every NULL subject keeps a refused
            // drawer owed for ever, so the drain stops on it.
            guard let producer = subjectProducers[handle] else { return 0 }
            return try await DutyBatchStep.debtCount(kind).run {
                try await estate.countSubjectDebt(includingPipelines: producer.regeneratesPipelines,
                                                  refusedBy: producer.pipelineVersion)
            }
        case .factExtraction:
            // Refused by the gate, nothing is owed, provider upgrades included.
            guard factExtractors[handle] != nil, try await factExtractionPermitted(for: handle) else { return 0 }
            let state = try await factExtractionWorkStatus(handle, now: now)
            // Rejected is settled (bits 28 and 29): reported, never owed.
            let upgrades = try await DutyBatchStep.upgradeDebt.run {
                try await providerUpgradeOwedCount(handle, taskID: "fact-extraction")
            }
            return state.runnable + state.inFlight + state.retrying + state.blocked + upgrades
        case .wingLexicon:
            let wings = try await DutyBatchStep.wingLexiconDebt.run { try await wingLexiconOwedWings(handle, now: now) }
            guard isStillOpen(handle, since: openGeneration) else {
                throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID)
            }
            retainOwedScopes(kind, wings, in: handle)
            return wings.count
        case .latticeScore:
            let ordinary = try await DutyBatchStep.latticeDebt.run { try await latticeScoreOwedCount(handle) }
            let upgrades = try await DutyBatchStep.latticeUpgradeDebt.run {
                try await providerUpgradeOwedCount(handle, taskID: "lattice-score")
            }
            return ordinary + upgrades
        case .roomTopics:
            let rooms = try await DutyBatchStep.roomTopicDebt.run { try await roomTopicsOwedRooms(handle) }
            guard isStillOpen(handle, since: openGeneration) else {
                throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID)
            }
            retainOwedScopes(kind, rooms, in: handle)
            return rooms.count
        case .anomalySweep:
            return try await anomalySweepOwedContainers(handle, now: now).count
        case .chestRebin:
            return try await chestRebinOwedRooms(handle).count
        case .retrainBasis:
            return try await DutyBatchStep.retrainDebt.run { try await basisRetrainOwed(for: handle) } ? 1 : 0
        case .factsBackfill:
            return 0
        }
    }
}
