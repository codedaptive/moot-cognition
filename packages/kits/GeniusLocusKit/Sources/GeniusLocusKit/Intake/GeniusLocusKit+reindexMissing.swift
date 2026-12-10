import CorpusKit
import EideticLib
import Foundation
import MootProductIdentity
import LocusKit
import OSLog
import SubstrateML

public extension GeniusLocusKit {
    /// Enqueue ingest jobs for every active drawer in the estate that is NOT
    /// already present in the Corpus BundleStore.
    ///
    /// Backfills the drawers the Corpus has not indexed. Each missing drawer is
    /// enqueued onto the Corpus ingest queue in bounded passes. The call waits
    /// for each pass to drain, or for the queue to make no progress for
    /// `reindexStallWindow` (that ends only this pass's wait, and the loop goes
    /// on to the next pass), and then runs the retrain tail. It does not
    /// return until all of that has finished, so call it from a background
    /// task (the `moot_reindex` / `moot_palace_import` pattern), or use
    /// `reindexMissingDeferred` which schedules that task for you.
    ///
    /// **Idempotent:** drawers already in the BundleStore (identified by
    /// `Corpus.indexedSourceIDs()`) are skipped. Calling this multiple times is
    /// safe — already-indexed drawers are never double-enqueued.
    ///
    /// **Bounded per pass, auto-continued:** at most `reindexMaxJobs` (10,000 by default)
    /// drawers are enqueued per pass. One sweep up front collects the missing
    /// list, and the internal loop enqueues that list in passes of that size.
    /// The loop stops when the list is exhausted or after 1000 passes, so
    /// drawers past that ceiling are not enqueued by this call; a later call's
    /// sweep picks them up. The per-pass cap prevents a single pass from
    /// starving live captures of encode capacity. One call therefore enqueues
    /// at most 1000 × `reindexMaxJobs` drawers.
    ///
    /// **No Corpus, no-op:** if no Corpus is registered for the estate (e.g. a
    /// `.locusOnly` estate), the drawer pass returns 0 immediately.
    ///
    /// After the drawer pass, every kg-fact still owed its two span vectors
    /// is encoded (`encodeOwedFactVectors`), and retired facts still holding
    /// vectors are cleared. The fact pass needs the span encoder and the
    /// vector store, not the Corpus, so it runs on every exit of the drawer
    /// pass, including "no Corpus" and "nothing to index".
    ///
    /// With or without `among`, a drawer with no index state and no live
    /// encode job is queued, and one that already has a live job is not
    /// queued twice.
    ///
    /// - Parameters:
    ///   - handle: The estate to reindex. Must be open.
    ///   - now: The operation instant used to stamp every queued job and for the
    ///     deferred Merkle rollup. Source records and derived vectors retain each
    ///     drawer's `filedAt`; the enqueue instant does not change that data date.
    ///   - retrainTail: Whether a large delta ends in the full basis retrain.
    ///     `moot_reindex` (a caller asking) passes true; the import tails pass
    ///     false and request the retrain through `requestRetrainIfResident`
    ///     instead, so a stdio serve does only what it was asked.
    ///   - among: Limits the sweep to those drawer IDs (see
    ///     `missingDrawerChanges`); nil sweeps the whole estate.
    ///   - drainWaitBudget: How long a small delta keeps retrying its drain
    ///     barrier while each 30 s wait ends in a drain timeout; nil keeps
    ///     retrying until the barrier returns, the wait fails another way, or
    ///     the task is cancelled. The budget is checked between waits, so it
    ///     can be passed by the last wait, which outlasts its window while the
    ///     drain progresses.
    /// - Returns: The number of drawers enqueued by the drawer pass: the total
    ///   across all passes, at most `reindexMaxJobs` per pass.
    /// - Throws: An estate-not-open error if the handle is stale; a corpus query
    ///   error if the indexed-source-IDs query fails; an estate recall error;
    ///   `CorpusKitError.drainTimeout` only when `drainWaitBudget` is spent;
    ///   `CancellationError` if the task is cancelled during the drain wait.
    public func reindexMissing(
        handle: EstateHandle,
        now: Date,
        retrainTail: Bool = true,
        among: Set<String>? = nil,
        drainWaitBudget: Duration? = nil
    ) async throws -> Int {
        // Checked before the bump, so a stale handle leaves no generation entry.
        _ = try estate(for: handle)
        // A recall's cached fetch never outlives this write: bumped at entry and exit.
        bumpRecallGeneration(handle)
        defer { bumpRecallGeneration(handle) }
        let drawers = try await reindexMissingDrawers(
            handle: handle, now: now, retrainTail: retrainTail, among: among,
            drainWaitBudget: drainWaitBudget)
        let facts = try await encodeOwedFactVectors(handle, now: now)
        if facts > 0 {
            Self.intakeLog.info(
                "reindexMissing: \(facts, privacy: .public) facts given their span vectors for estate \(handle.estateUUID, privacy: .public)")
        }
        return drawers
    }
}
