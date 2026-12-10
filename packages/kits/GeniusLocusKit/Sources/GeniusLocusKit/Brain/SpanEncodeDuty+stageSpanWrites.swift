import CorpusKit
import MootProductIdentity
import OSLog
import SynapseKit

private let log = Logger(subsystem: MootProductIdentity.Logging.subsystem, category: "GeniusLocusKit")

extension SpanEncodeDuty {

    /// The per-drawer encode step of `_encodeBatch`: each plan's vectors
    /// (its range of `batchVectors` when given, else the drawer's own
    /// `encodeSpans` call over its range of `allTexts`) turned into the
    /// drawer's span write under `spec`. Never throws.
    ///
    /// - Returns: the staged writes in plan order, and the drawers that
    ///   failed.
    static func stageSpanWrites(
        _ plans: [SpanBatchPlan],
        allTexts: [String],
        batchVectors: [[Float]]?,
        encoder: any SpanEncoder,
        spec: EncoderModelSpec
    ) async -> (staged: [StagedSpanWrite], failed: Int) {
        var staged: [StagedSpanWrite] = []
        var failed = 0
        for plan in plans {
            let item = plan.item
            do {
                let vectors: [[Float]]
                if let batchVectors {
                    vectors = Array(batchVectors[plan.range])
                } else {
                    vectors = try await encoder.encodeSpans(Array(allTexts[plan.range]))
                    precondition(vectors.count == plan.bounds.count,
                        "encoder returned \(vectors.count) vectors for \(plan.bounds.count) spans")
                }
                let inputs = spanInputs(content: item.content, bounds: plan.bounds, vectors: vectors)
                staged.append((item, SpanVectorWrite(itemID: item.id, modelID: spec.modelID,
                                                     modelVersion: spec.modelVersion, spans: inputs)))
            } catch {
                // Per-drawer failure is non-fatal: bit 27 stays clear, drawer
                // retries on next pump. Each drawer's error is isolated — a
                // failure on one does not abort the remaining batch, unless it
                // is lane-fatal: then the drawers after it stay owed, and the
                // ones already staged are still written.
                failed += 1
                log.warning("spanEncode: drawer=\(item.id, privacy: .public) error: \(error, privacy: .public)")
                if SpanEncoderLaneFault.isLaneFatal(error) { break }
            }
        }
        return (staged, failed)
    }
}
