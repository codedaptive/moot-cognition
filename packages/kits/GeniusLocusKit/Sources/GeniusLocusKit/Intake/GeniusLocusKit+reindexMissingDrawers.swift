// Over 150 lines: reindexMissingDrawers(handle:now:retrainTail:among:drainWaitBudget:) is one function; splitting its body would be a logic change.

import CorpusKit
import EideticLib
import Foundation
import LocusKit
import SubstrateML

public extension GeniusLocusKit {
    /// The drawer pass of `reindexMissing`: sweep the drawers the Corpus has
    /// not indexed, enqueue them in bounded passes, and run the retrain tail.
    ///
    /// The handle resolves through the registry first (SPEC B-2): a closed,
    /// never-opened or mid-close handle throws `estateNotOpen`, even while a
    /// Corpus is still registered for it. An open estate with no Corpus
    /// returns 0.
    internal func reindexMissingDrawers(
        handle: EstateHandle,
        now: Date,
        retrainTail: Bool,
        among: Set<String>?,
        drainWaitBudget: Duration?
    ) async throws -> Int {
        let estate = try estate(for: handle)
        // An open estate with no Corpus has no semantic lane to feed.
        guard let corpus = corpusKits[handle] else { return 0 }
        // moot_rebuild_status span: open for the whole backfill (incl. the
        // retrain tail), closed on every exit path.
        let span = openDerivedRebuildSpan(handle)
        defer { closeDerivedRebuildSpan(handle, span) }

        // Snapshot the missing work once (`missingDrawerChanges`: a by-ID lookup
        // of `among`, or a bounded paged walk of the drawers table). Subsequent
        // passes enqueue slices of this list instead of rescanning the estate.
        // Regular live captures have their own enqueue; row-only captures that
        // arrive after this snapshot need a later sweep.
        let sweep = try await missingDrawerChanges(corpus: corpus, estate: estate, among: among, now: now)
        let uncappedBatch = sweep.changes
        let scannedCount = sweep.scanned
        let indexedCount = sweep.indexedCount

        if uncappedBatch.isEmpty {
            GLKLog.kit.info(
                "reindexMissing: nothing to index for estate \(handle.estateUUID, privacy: .public) — reindex tail skipped")
            return 0
        }

        // The sweep above saw the WHOLE missing set — classify the import
        // size once, up front.
        // Small = the missing set is under deltaReindexThresholdPercent of
        // the sources already indexed. An EMPTY corpus is never small (a
        // cold initial load must take the full train-once+embed-once path).
        let smallDelta = indexedCount > 0
            && uncappedBatch.count * 100
                < indexedCount * Self.deltaReindexThresholdPercent

        // Auto-continuation loop: each pass enqueues at most reindexMaxJobs
        // drawers from the pre-computed missing list, then POLLS their drain
        // before advancing to the next slice, until the list is exhausted or
        // 1000 passes have run. A large import is enqueued across passes with
        // pass ends early when the queue makes no progress for
        // reindexStallWindow; that ends only this pass's wait, and the loop
        // goes on to the next slice. The actor interleaves awaits, so the
        // daemon stays responsive during the (possibly long) drain. The
        // 1000-pass ceiling is a backstop (covers 10M drawers at the 10k cap).
        var total = 0
        var missingOffset = 0
        for _ in 0..<1000 {
            guard missingOffset < uncappedBatch.count else { break }  // every missing drawer enqueued — done

            // Cap this pass to reindexMaxJobs so a single pass cannot flood the
            // encode queue and starve live captures.
            let passEnd = min(missingOffset + reindexMaxJobs, uncappedBatch.count)
            let batch = Array(uncappedBatch[missingOffset..<passEnd])
            missingOffset = passEnd

            // Batch-enqueue in bounded groups so the backend commits once per
            // group instead of once per job.
            //
            // drain worker bootstrap-trains on first ingest and embeds each
            // Drawer through the live basis as it ingests. The small-vs-large
            // delta decision made above controls ONLY whether the full-corpus
            // retrain tail (`corpus.reindex`) runs afterward — large imports
            // get their basis retrained on the whole corpus and every Drawer
            // re-embedded into a shadow generation at the tail; small deltas
            // keep the drain worker's live-basis embeds with no tail.
            // Durable queue.sqlite either way, so a crash mid-import
            // cold-starts: the drain worker reclaims orphaned rows and resumes.
            let enqueueChunk = 1024
            var offset = 0
            while offset < batch.count {
                let end = min(offset + enqueueChunk, batch.count)
                try await corpus.enqueueChangeBatch(Array(batch[offset..<end]))
                offset = end
            }
            total += batch.count
            GLKLog.kit.info(
                "reindexMissing: enqueued \(batch.count, privacy: .public) drawers on the encode stream (\(smallDelta ? "no retrain tail" : "full retrain tail queued", privacy: .public)) for estate \(handle.estateUUID, privacy: .public) (\(scannedCount, privacy: .public) scanned, \(indexedCount, privacy: .public) already indexed at sweep time, \(sweep.alreadyQueued, privacy: .public) skipped: job already live)")

            // Wait for THIS pass to reach TRUE idle before advancing to the next
            // slice, so an in-flight batch is never starved of drain capacity by
            // the next pass's enqueue.
            //
            // POLL, do not pump — the single lease-holding drain worker
            // (the importDrainPass / ingestDrainPass workers) owns the drain; this loop
            // was enqueued on.
            //
            // The wait is bounded by progress, not by a fixed total: it ends
            // when the outstanding count reaches zero, or when it has not
            // fallen for `reindexStallWindow` (nobody is draining — e.g. the
            // jobs sit claimed by a process that was killed and no drainer
            // holds the lease yet). The stalled jobs stay queued for whichever
            // drainer runs next. The clock read is infrastructure polling, not
            // engine state.
            var lowestOutstanding = Int.max
            var lastProgress = Date()
            while true {
                let depth = (try? await corpus.ingestQueueDepth()) ?? (pending: 0, inFlight: 0)
                let outstanding = depth.pending + depth.inFlight
                if outstanding == 0 { break }
                if outstanding < lowestOutstanding {
                    lowestOutstanding = outstanding
                    lastProgress = Date()
                } else if Date().timeIntervalSince(lastProgress) >= self.reindexStallWindow {
                    GLKLog.kit.warning(
                        "reindexMissing: encode queue made no progress for \(self.reindexStallWindow, privacy: .public)s with \(outstanding, privacy: .public) job(s) outstanding for estate \(handle.estateUUID, privacy: .public) — not waiting further; the jobs stay queued for the next drainer")
                    break
                }
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
        }

        // total == 0 is unreachable here: the empty-sweep case (nothing was
        // missing — no new Drawers would enter the corpus, so the basis,
        // every embedding, and the Merkle tree are exactly as current as
        // before this call, and the O(corpus) tail below would be pure
        // waste, observed: an UNCHANGED vault reimport into a 50k estate
        // burned ~70 min of full retrain + re-embed for a no-op) already
        // returned early, right after the sweep, before `smallDelta` was
        // even classified. A previously interrupted import (structural rows present
        // but basis stale) is repaired by the explicit `moot_reindex` tool,
        // which exists for exactly that.
        if smallDelta {
            // Small delta: every enqueued Drawer was already embedded through the
            // LIVE basis by the encode drain. Await the barrier — it publishes
            // the resident vector index, the searchability contract — in 30 s
            // waits, retrying each wait that ends in a drain timeout (the drain
            // may be held by a concurrent reindex; CORPUSKIT_SPEC B-31) until
            // `drainWaitBudget` is spent, and skip the full retrain. New
            // vocabulary enters the basis at the next large import, explicit
            // `moot_reindex`, or maintenance.
            let drainWaitStart = ContinuousClock.now
            try await awaitDrainRetryingTimeout(
                window: .seconds(30),
                budget: drainWaitBudget,
                elapsed: { drainWaitStart.duration(to: .now) },
                attempt: { try await corpus.awaitIngestDrain(timeout: $0) },
                onTimeout: { error in
                    GLKLog.kit.warning(
                        "reindexMissing: drain wait timed out (\(String(describing: error), privacy: .public)) for estate \(handle.estateUUID, privacy: .public); waiting again")
                })
            GLKLog.kit.info(
                "reindexMissing: small delta (\(total, privacy: .public) drawers) embedded via the live basis for estate \(handle.estateUUID, privacy: .public) — full retrain skipped (moot_reindex retrains on demand)")
        } else if !retrainTail {
            // An import tail: the basis is left to whoever asks (the
            // resident's queued retrain-basis duty, `mootx01 drain`, or
            // `moot_reindex`).
            GLKLog.kit.info(
                "reindexMissing: large delta (\(total, privacy: .public) drawers) encoded for estate \(handle.estateUUID, privacy: .public) — basis retrain left to the caller")
        } else {
            // Full-corpus embedding-basis retrain, so the DENSE (semantic /
            // vector / RAG) recall lane is query-ready the moment the import
            // cycle completes.
            //
            // The loop above enqueues the missing Drawers (up to 1000 passes),
            // and their jobs BM25 (lexical) index each Drawer as they drain —
            // but bulk ingest
            // deliberately does NOT embed. A query term that appears only in an
            // unembedded Drawer reads dense_lane:dark:vocabMiss until the basis
            // is trained on the whole corpus and every Drawer embedded into that
            // space. CorpusKit reindex does exactly that (train over all active
            // Drawers, then re-embed → one index rebuild). Lexical (BM25)
            // and structured (Locus) recall are already live for each Drawer
            // once its job drains; THIS is the step that lights up semantic
            // recall, so it belongs at the tail of the import cycle, not on a
            // later cadence.
            try await corpus.reindex(now: now)
        }

        // NT_R1: the deferred Merkle rollup, once, after the drawer pass. A call
        // scoped to its own drawers (an import tail, `among`) rolls up only
        // the rooms and wings those drawers live in plus the estate root: the
        // rest of the tree did not change, so the roots are the full
        // recompute's, and a seed of many files does not pay one
        // whole-estate pass per file. An unscoped call (`moot_reindex`, the
        // repair path) keeps the full-tree pass.
        if let among {
            try await estate.rollupRoomsForDrawers(Array(among))
        } else {
            try await estate.rollupAllMerkleRoots(now: now)
        }

        // C3 reindex-completion marker: the CYCLE tier-3 boundary — a row's
        // own novel vocabulary is semantically findable only after the first
        // basis retrain that follows it, and this is the one chokepoint every
        // reindex driver (moot_reindex tool, import tail, settle) flows
        // through. Estate-anchored like the dream brackets; same flag, same
        // best-effort-but-logged posture as the A2 markers. Sealed even on
        // the small-delta path (the live-basis embed still completes encode
        // coverage; the marker's rows count says what this pass indexed).
        if Self.encodeMarkersEnabled {
            do {
                try await estate.appendReindexCompleteMarker(
                    rowCount: total,
                    unitSessionID: UUID().uuidString.lowercased(),
                    at: now
                )
            } catch {
                GLKLog.kit.warning("reindexComplete marker failed: \(error, privacy: .public)")
            }
        }

        return total
    }
}
