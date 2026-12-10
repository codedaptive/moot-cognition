import CorpusKit
import Foundation
import LocusKit
import MootProductIdentity
import OSLog
import SynapseKit

private let log = Logger(subsystem: MootProductIdentity.Logging.subsystem, category: "GeniusLocusKit")

extension GeniusLocusKit {

    /// One fact of `encodeFactVectors`: its two vectors, then its rows
    /// (`writeFactVectors`), counted into `tally`. The vectors are
    /// `batchVectors` (the fact's slice of the batch call) when given, else
    /// the fact's own `encodeSpans` call, which must return exactly two.
    ///
    /// A failed own encode counts the fact failed and last attempted, unless
    /// the caller is cancelled or the error is lane-fatal
    /// (`SpanEncoderLaneFault`): then the fact is not counted at all. The
    /// cancellation and `stillOpen` checks sit after the vectors are in hand
    /// and before the row write, so a close that lands during the own encode
    /// is seen as surely as one that landed during the batch call; a fact
    /// stopped there is not counted either.
    ///
    /// - Returns: false when the pass must end before the next fact.
    func payFactVectors(
        _ handle: EstateHandle,
        estate: LocusKit.Estate,
        fact: KGFact,
        batchVectors: [[Float]]?,
        encoder: any SpanEncoder,
        store: VectorStore,
        now: Date,
        stillOpen: () -> Bool,
        tally: inout (encoded: Int, failed: Int, lastAttemptedID: String?)
    ) async -> Bool {
        let vectors: [[Float]]
        do {
            if let batchVectors {
                vectors = batchVectors
            } else {
                vectors = try await encoder.encodeSpans(FactVectorHalves.texts(of: fact))
                guard vectors.count == 2 else {
                    throw EncoderError.inferenceFailed(
                        "encoder returned \(vectors.count) vectors for the 2 halves of fact \(fact.id)")
                }
            }
        } catch {
            if Task.isCancelled || SpanEncoderLaneFault.isLaneFatal(error) { return false }
            tally.failed += 1
            tally.lastAttemptedID = fact.id
            log.warning("factVectors: fact=\(fact.id, privacy: .public) error: \(error, privacy: .public)")
            return true
        }
        if Task.isCancelled || !stillOpen() { return false }
        tally.lastAttemptedID = fact.id
        return await writeFactVectors(
            handle, estate: estate, fact: fact, vectors: vectors, spec: encoder.spec, store: store,
            now: now, stillOpen: stillOpen, tally: &tally)
    }
}
