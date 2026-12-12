import CorpusKit
import CorpusKitProviders
import Foundation
import LocusKit

extension GeniusLocusKit {
    /// The room-topics duty batch: build up to `limit` of the rooms the duty
    /// census counts owed (`dutyOwedScopes`), each from one cohort read. A
    /// built room leaves the census's list; a refused build (over budget, no
    /// vocabulary) is reported, stays owed, and is not attempted again until
    /// the duty is counted fresh, so it neither counts toward `limit` nor
    /// stops the rooms after it; a room found settled since the count leaves
    /// the list unbuilt. Returns the report of every build attempted. A
    /// close, or a close and reopen, during the batch's awaits throws
    /// `estateNotOpen` before the next census write.
    public func runRoomTopicsBatch(_ handle: EstateHandle, limit: Int = 1,
                                   now: Date) async throws -> [String: RoomTopicBuildReport] {
        try requireMounted(handle, verb: "runRoomTopicsBatch")
        guard let corpus = corpusKits[handle] else { return [:] }
        let openGeneration = derivedRebuildGenerations[handle] // read before any await
        let resources = await corpus.scopedLSAResources()
        let store = RoomTopicStore(storage: resources.storage, vectorStore: resources.vectorStore)
        let options = RoomTopicBuildOptions()
        var reports: [String: RoomTopicBuildReport] = [:]
        var built = 0
        for room in try await dutyOwedScopes(.roomTopics, in: handle, now: now) {
            if built >= max(0, limit) || Task.isCancelled { break }
            let eligible = try await roomTopicEligible(handle, roomID: room, maxDocuments: options.maxDocuments)
            let cohort = try await roomTopicDocuments(handle, eligible)
            guard cohort.count >= 3, try await store.needsRebuild(roomID: room, currentDocuments: cohort) else {
                guard isStillOpen(handle, since: openGeneration) else {
                    throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID)
                }
                dutyScopePaid(.roomTopics, scope: room, in: handle)
                continue
            }
            let report = try await buildRoomTopics(handle, roomID: room, cohort: cohort,
                                                   membership: roomTopicMembership(eligible), now: now, options: options)
            guard isStillOpen(handle, since: openGeneration) else {
                throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID)
            }
            if report.completed {
                dutyScopePaid(.roomTopics, scope: room, in: handle)
                built += 1
            } else {
                dutyScopeRefused(.roomTopics, scope: room, in: handle)
            }
            reports[room] = report
        }
        return reports
    }
}
