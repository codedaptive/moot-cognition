// Fixtures for stale-handle and close-window integration tests.
//
// The close-window rows hand-build the state `close` leaves mid-way (registry
// entry dropped, storage kept), because a real close cannot be interleaved with
// a duty call deterministically. No window where a close, or a close and
// reopen, lands mid-call has a test; among them: the census and work-status
// reads `enqueueDuty` makes first, inside `ensureDreamingQueue`'s awaits
// (while it opens the queue), `enqueueDuty`'s pending-count, payload and send
// awaits (each followed by an open check before anything is stored), and the
// mount's claim reclaim after the cache is set (the HLC seam checks after it).
// Reaching any of them needs a suspension inside those awaits; no seam exists
// for one, and sleeps would make the test timing.
import Testing
@testable import GeniusLocusKit

enum StaleHandleVerb: String, CaseIterable, Sendable {
    case reclaim, drain, enqueueRetrain, enqueueFacts, pay
    case rebuildAll, rebuildCentroids, removeSources, foldSources, containerSignal
    case finishAccepted, finishRejected, upgradeOwed, prepareUpgrade
    case arcticSignal, scopedLSA, rebuildWing, rebuildScopedWingLexicons
    case encodeOwedFactVectors, rebuildWingLexicon, reindexMissing
}

enum Staleness: String, CaseIterable, Sendable { case closed, neverOpened }

struct StaleHandleRow: Sendable, CustomTestStringConvertible {
    let verb: StaleHandleVerb
    let staleness: Staleness
    var testDescription: String { "\(verb.rawValue)-\(staleness.rawValue)" }
}

let staleHandleRows = StaleHandleVerb.allCases.flatMap { verb in
    Staleness.allCases.map { StaleHandleRow(verb: verb, staleness: $0) }
}

enum DefaultRead: String, CaseIterable, Sendable { case basisRetrainOwed, encodeUnqueuedOwed }

// The owed reads also have a mid-close row: the close window (registry entry
// and the queue and clock dropped, Corpus and storage kept) over an estate whose Corpus owes a retrain.
enum OwedReadStaleness: String, CaseIterable, Sendable { case closed, neverOpened, midClose }

struct DefaultReadRow: Sendable, CustomTestStringConvertible {
    let read: DefaultRead
    let staleness: OwedReadStaleness
    var testDescription: String { "\(read.rawValue)-\(staleness.rawValue)" }
}

let defaultReadRows = DefaultRead.allCases.flatMap { read in
    OwedReadStaleness.allCases.map { DefaultReadRow(read: read, staleness: $0) }
}

enum CloseWindowVerb: String, CaseIterable, Sendable {
    case reclaim, drain, enqueueRetrain, enqueueFacts, pay
}

extension GeniusLocusKit {
    // Close removes these entries before it clears storage; restore the estate for cleanup.
    func withCloseWindow<T: Sendable>(
        _ handle: EstateHandle, body: @Sendable () async throws -> T
    ) async rethrows -> T {
        let estate = registry.removeValue(forKey: handle)
        dreamingQueues[handle] = nil
        dreamingHLCs[handle] = nil
        defer { registry[handle] = estate }
        return try await body()
    }
}
