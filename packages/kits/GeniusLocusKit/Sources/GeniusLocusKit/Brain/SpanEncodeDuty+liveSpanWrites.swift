import MootProductIdentity
import OSLog
import SynapseKit

private let log = Logger(subsystem: MootProductIdentity.Logging.subsystem, category: "GeniusLocusKit")

extension SpanEncodeDuty {

    /// The liveness recheck of `_encodeBatch`: the staged writes whose
    /// drawer is still live with the content it was encoded from. Never
    /// throws.
    ///
    /// - Returns: the live writes in staged order, the drawers skipped, and
    ///   the drawers whose recheck read failed.
    static func liveSpanWrites(
        _ staged: [StagedSpanWrite],
        context: some SpanEncodeEstateContext
    ) async -> (live: [StagedSpanWrite], skipped: Int, failed: Int) {
        var live: [StagedSpanWrite] = []
        var skipped = 0, failed = 0
        // SECURITY: liveness recheck (destruction contract), every staged
        // drawer, after all encoding and immediately before the write. The
        // pending snapshot was read before the drawers were encoded; an erase
        // or a content write that landed in between must not be undone by a
        // span write that recreates content-derived rows for a tombstoned
        // drawer, or stamps spans of the old text with a content version the
        // drawer no longer has. Skip when the drawer is gone or tombstoned, or
        // when its current content no longer hashes to the version stamped on
        // the spans; bit 27 stays clear, so a rewritten drawer is re-encoded
        // on the next pump from its current content.
        for entry in staged {
            do {
                let encodedVersion = SpanContentVersion.fnv1a64(entry.item.content)
                guard let liveContent = try await context.liveSpanEncodeContent(drawerID: entry.item.id),
                      SpanContentVersion.fnv1a64(liveContent) == encodedVersion else {
                    skipped += 1
                    log.info("spanEncode: drawer=\(entry.item.id, privacy: .public) erased or rewritten during encode — span write skipped")
                    continue
                }
                live.append(entry)
            } catch {
                failed += 1
                log.warning("spanEncode: drawer=\(entry.item.id, privacy: .public) error: \(error, privacy: .public)")
            }
        }
        return (live, skipped, failed)
    }
}
