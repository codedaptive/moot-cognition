import FactExtractionKit
import Foundation
import LocusKit
import PersistenceKit
import QueueKit
import SubstrateTypes

private struct FactExtractionSweep: Codable {
    var afterSourceID: String?
    var recipeID: String? = nil // older checkpoints decode without this field
}

extension GeniusLocusKit {
    func prepareFactExtractionBatch(_ handle: EstateHandle, limit requestedLimit: Int, now: Date, executionRequest: LocalExecutionRequest = .backgroundBatch) async throws -> FactExtractionBatchWork? {
        guard try await factExtractionPermitted(for: handle) else { return nil }
        let limit = executionRequest == .foregroundSingleSource ? min(1, requestedLimit) : requestedLimit
        guard limit > 0, let extractor = factExtractors[handle],
              let recipeID = factExtractorRecipeIDs[handle] else { return nil }
        try await refreshFactProviderRegistration(for: handle, now: EpochMillis.from(now))
        let estate = try estate(for: handle)
        // Read once per batch, before the lease, so a floor the user sets applies from the next batch.
        // An unset floor takes the extractor's default (a judge package's `default_cut`), then the default.
        let confidenceFloor = try await storedFactConfidenceFloor(for: handle)
            ?? extractor.defaultConfidenceFloor ?? FactConfidenceFloor.defaultValue
        let checkpoints = try await factCheckpoints(handle)
        guard let lease = try checkpoints.acquireDrainLease(stream: DutyKind.factExtraction.streamID) else { return nil }
        if checkpoints.isPersistent, let queue = dreamingQueues[handle] {
            _ = try await queue.reclaimInFlight(stream: DutyKind.factExtraction.streamID)
        }
        let sweepID = Self.factWorkID("sweep")
        let sweepStream = StreamID(rawValue: "fact-extraction-sweep")
        let previous = try await checkpoints.read(id: sweepID, stream: sweepStream)
        let sweep = try previous.map { try JSONDecoder().decode(FactExtractionSweep.self, from: $0) }
        // Activation clears extraction debt estate-wide. A cursor from the old
        // recipe must not skip newly re-owed sources until a later batch.
        let afterSourceID = sweep?.recipeID == recipeID ? sweep?.afterSourceID : nil
        var pending = try await estate.factExtractionDebtBatch(limit: limit, afterDrawerID: afterSourceID)
        let wrapped = pending.isEmpty && afterSourceID != nil
        if wrapped { pending = try await estate.factExtractionDebtBatch(limit: limit) }
        // The cursor advances even when every selected record is deferred or
        // rejected. Falling off the tail wraps to the head on the next pass.
        let cursor = FactExtractionSweep(afterSourceID: pending.last?.id, recipeID: recipeID)
        _ = try await checkpoints.compareAndSwap(id: sweepID, stream: sweepStream,
            expected: previous, payload: try JSONEncoder().encode(cursor),
            stamp: HLC(physicalTime: EpochMillis.from(now), logicalCount: 0, nodeID: 0))
        guard let derivationStorage = storages[handle] else {
            throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID)
        }
        let derivations = DerivationStore(storage: derivationStorage)
        let context = try await preferredWorkerContext(for: handle, taskID: FactDerivationAdapter.taskID)
        var upgrades: [String: ProviderUpgradeTicket] = [:]
        var upgradeContexts: [String: PreferredWorkerContext] = [:]
        var upgradeSources: [Drawer] = []
        for ticket in try await prepareProviderUpgradeBatch(handle, taskID: FactDerivationAdapter.taskID, limit: limit,
            now: EpochMillis.from(now)) {
            guard let source = try await estate.getDrawers(ids: [ticket.workKey.sourceRevision.sourceID]).first else { continue }
            let work = extractor is any ShapedFactExtractor ? FactDerivationAdapter.typedWorkKey(estateID: handle.estateUUID.uuidString.lowercased(), source: source)
                : FactDerivationAdapter.workKey(estateID: handle.estateUUID.uuidString.lowercased(), source: source)
            guard work == ticket.workKey, let selected = try await providerUpgradeContext(ticket, for: handle) else { continue }
            upgrades[source.id] = ticket; upgradeContexts[source.id] = selected; upgradeSources.append(source)
        }
        pending = Array((upgradeSources + pending.filter { upgrades[$0.id] == nil }).prefix(limit))
        // The batch this returns writes checkpoints and facts bits the audit
        // log does not carry, so the census takes its next count fresh. It is
        // marked here, where every batch is born, rather than by each caller:
        // the drain and the compatibility entry both prepare through this seam.
        dutyBatchRan(.factExtraction, in: handle)
        return FactExtractionBatchWork(estateID: handle.estateUUID.uuidString.lowercased(),
            coordination: context, upgrades: upgrades, upgradeContexts: upgradeContexts,
            revalidateUpgrade: { ticket in try await self.providerUpgradeContext(ticket, for: handle) }, executionRequest: executionRequest,
            localExecutionInput: localExecutionInputProviders[handle], localMode: context?.device.mode ?? .auto,
            derivations: derivations, drawers: pending, extractor: extractor, recipeID: recipeID,
            qualifier: factQualifiers[handle], qualificationPolicy: factQualificationPolicies[handle],
            languageHint: factQualificationLanguages[handle], qualificationStorage: derivationStorage,
            checkpoints: checkpoints, store: try await ensureKGStore(for: handle), now: now,
            traversedForward: !wrapped && !pending.isEmpty, lease: lease,
            sourceLeaseSeconds: dutyLimits(for: handle).factSourceLeaseSeconds, confidenceFloor: confidenceFloor)
    }
}
