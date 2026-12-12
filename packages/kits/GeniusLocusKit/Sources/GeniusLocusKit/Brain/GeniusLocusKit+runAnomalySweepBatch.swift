import EngramLib
import Foundation
import QueueKit
import SubstrateTypes
import LocusKit
import SubstrateML

extension GeniusLocusKit {

    /// After a scoring: the container leaves the retained owed set unless a
    /// write marked its row dirty again while it was being scored (the
    /// pairwise loop runs detached, so verbs land between the score and
    /// this read). A close, or a close and reopen, during the read throws
    /// `estateNotOpen`: the owed set it would edit is not this open's.
    private func settleAnomalySweepContainer(_ container: AnomalyContainer, checkpoints: QueueCheckpointStore,
                                             for handle: EstateHandle, openGeneration: UInt64?) async throws {
        let (_, row) = try await readRoster(checkpoints, containerNodeId: container.nodeId)
        guard isStillOpen(handle, since: openGeneration) else {
            throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID)
        }
        if row?.dirty != true { anomalySweepOwedByHandle[handle]?.remove(container) }
    }

    /// Score up to `limit` owed containers and mark them clean. Returns the
    /// containers scored; the retained owed set carries the remainder
    /// forward for the duty queue.
    ///
    /// Reports the pay-down to the census (`dutyBatchPaid`): the owed count is
    /// the retained set, and what this batch scored left it, so the count
    /// drops by it instead of being taken again; `drainDuty` leaves the
    /// sweep's census to this (`DutyKind.settlesOwnCensus`). A batch that
    /// scored nothing is counted fresh. A close, or a close and reopen,
    /// during the batch's awaits throws `estateNotOpen` and reports nothing
    /// to the census.
    func runAnomalySweepBatch(_ handle: EstateHandle, limit: Int, now: Date) async throws -> Int {
        let estate = try estate(for: handle)
        let openGeneration = derivedRebuildGenerations[handle] // read before any await
        let checkpoints = try await factCheckpoints(handle)
        var scored = 0
        for container in try await anomalySweepOwedContainers(handle, now: now).prefix(max(0, limit)) {
            _ = try await scoreContainer(estate: estate, checkpoints: checkpoints, container: container,
                                         threshold: Self.anomalySweepDefaultThreshold, whole: false, now: now)
            try await settleAnomalySweepContainer(container, checkpoints: checkpoints, for: handle,
                                                  openGeneration: openGeneration)
            scored += 1
        }
        if scored > 0 {
            GLKLog.kit.debug("anomalySweepBatch: \(scored, privacy: .public) container(s) scored")
        }
        guard isStillOpen(handle, since: openGeneration) else {
            throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID)
        }
        if scored == 0 {
            dutyBatchRan(.anomalySweep, in: handle)
        } else {
            dutyBatchPaid(.anomalySweep, units: scored, in: handle)
        }
        return scored
    }
}
