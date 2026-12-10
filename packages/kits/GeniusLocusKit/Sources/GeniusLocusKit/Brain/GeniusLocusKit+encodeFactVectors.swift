import Foundation
import MootProductIdentity
import CorpusKit
import LocusKit
import OSLog
import SubstrateKernel
import SubstrateTypes
import SynapseKit

extension GeniusLocusKit {
    /// Encode `facts`' halves and write their rows, setting bit 14 on each
    /// fact written. Both halves of every fact go to the encoder in ONE
    /// `encodeSpans` call (ADR-028 E1, as the drawer batch); when that call
    /// fails or returns the wrong count, each fact is encoded on its own so
    /// one bad fact costs itself, not the batch. A lane-fatal error
    /// (`SpanEncoderLaneFault`) ends the pass instead: from the batch call it
    /// returns (0, 0, nil) with no fact encoded on its own, and from a fact's
    /// own encode it stops before the next fact, that fact counted
    /// neither as encoded, failed nor last attempted. The facts not written stay owed.
    ///
    /// A fact retired between the debt read and the write still gets its
    /// rows and its bit, and each written fact is then re-read
    /// (`reclaimIfRetiredAfterWrite`): a fact retired by then has the rows
    /// just written deleted here, so a retire verb whose delete ran before
    /// this write and whose bit clear runs after it cannot leave rows the
    /// sweep never reads.
    ///
    /// A cancelled caller (the detached import-tail pass, cancelled by
    /// `close`; a duty batch whose task is cancelled) writes nothing more:
    /// the check runs before each fact's row write, after the fact's vectors
    /// are in hand, whether they came from the batch call or from the
    /// fact's own encode after the batch call failed. A pass resumed from
    /// its encoder after the estate closed therefore writes no row, sets no
    /// bit and runs no reclaim, and the rest of its page stays owed for the
    /// duty. A per-fact encode that fails once the caller is cancelled ends
    /// the loop too, without counting the fact.
    ///
    /// The duty batch passes `openGeneration`, the span generation it read
    /// on entry, and `estate`, resolved then: the fact's row write, its bit
    /// 14 write and its reclaim are each made only while the estate is still
    /// that open (`isSameOpen`), so a close during the encode, the row write
    /// or the bit write, reopen or not, ends the loop and the facts left stay
    /// owed. A reclaim skipped that way needs no retry here: the reclaim
    /// resolves the handle, so after a close it would read and write the
    /// reopened estate, where a fact retired since already carries bit 14 (the
    /// bit write landed) and the duty's retired-fact sweep deletes its rows.
    /// The import-tail pass passes nil and relies on cancellation alone
    /// (`close` cancels it).
    ///
    /// - Returns: the facts written, the facts that failed, and the id of
    ///   the last fact attempted (written, or failed on its own), nil when
    ///   the caller was cancelled, or the estate closed, before the first.
    ///   The duty's cursor moves to it (`runFactVectorBatch`), never past a
    ///   fact left unattempted.
    func encodeFactVectors(
        _ handle: EstateHandle,
        estate: LocusKit.Estate,
        facts: [KGFact],
        encoder: any SpanEncoder,
        store: VectorStore,
        now: Date,
        openGeneration: UInt64?
    ) async throws -> (encoded: Int, failed: Int, lastAttemptedID: String?) {
        guard !facts.isEmpty else { return (0, 0, nil) }
        // A bulk lane: an encoder that asked for the Neural Engine and is on a
        // fallback tries the engine again before it runs (a no-op on the
        // engine, or for an encoder an operator put on the GPU or the CPU).
        await encoder.reattemptEngine()
        // nil: unfenced (the import-tail pass); otherwise the duty's open.
        func stillOpen() -> Bool { openGeneration == nil || isSameOpen(handle, openGeneration) }
        let batchVectors: [[Float]]?
        do {
            batchVectors = try await encodeFactBatch(facts, encoder: encoder)
        } catch {
            // Only a lane-fatal error reaches here: every fact stays owed.
            return (0, 0, nil)
        }
        var tally: (encoded: Int, failed: Int, lastAttemptedID: String?) = (0, 0, nil)
        for (offset, fact) in facts.enumerated() {
            let ownVectors = batchVectors.map { Array($0[(offset * 2)..<(offset * 2 + 2)]) }
            guard await payFactVectors(
                handle, estate: estate, fact: fact, batchVectors: ownVectors, encoder: encoder,
                store: store, now: now, stillOpen: stillOpen, tally: &tally) else { break }
        }
        return tally
    }
}
