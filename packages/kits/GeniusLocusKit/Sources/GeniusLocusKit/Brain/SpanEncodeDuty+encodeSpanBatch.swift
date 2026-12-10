import CorpusKit
import MootProductIdentity
import OSLog

private let log = Logger(subsystem: MootProductIdentity.Logging.subsystem, category: "GeniusLocusKit")

extension SpanEncodeDuty {

    /// The batch step of `_encodeBatch`: one `encodeSpans` call over
    /// `allTexts` (ADR-028 E1; the encoder chunks the list itself). Returns
    /// nil with no call when `allTexts` is empty, and nil when the call fails
    /// or returns the wrong count, so the caller encodes each drawer on its
    /// own and one bad drawer costs itself, not the batch. A lane-fatal error
    /// (`SpanEncoderLaneFault`) is rethrown instead: a drawer's own call
    /// would only reach the dead model again, so every drawer stays owed.
    static func encodeSpanBatch(_ allTexts: [String], encoder: any SpanEncoder) async throws -> [[Float]]? {
        guard !allTexts.isEmpty else { return nil }
        do {
            let vectors = try await encoder.encodeSpans(allTexts)
            guard vectors.count == allTexts.count else {
                log.warning("spanEncode: batch encoder returned \(vectors.count, privacy: .public) vectors for \(allTexts.count, privacy: .public) spans — encoding per drawer")
                return nil
            }
            return vectors
        } catch where SpanEncoderLaneFault.isLaneFatal(error) {
            log.warning("spanEncode: batch encode failed (\(error, privacy: .public)) — lane off, drawers left owed")
            throw error
        } catch {
            log.warning("spanEncode: batch encode failed (\(error, privacy: .public)) — encoding per drawer")
            return nil
        }
    }
}
