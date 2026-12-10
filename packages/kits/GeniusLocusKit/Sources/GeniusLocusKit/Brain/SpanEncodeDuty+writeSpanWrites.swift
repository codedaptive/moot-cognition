import MootProductIdentity
import OSLog
import SynapseKit

private let log = Logger(subsystem: MootProductIdentity.Logging.subsystem, category: "GeniusLocusKit")

extension SpanEncodeDuty {

    /// The write step of `_encodeBatch`: every live drawer's span rows in one
    /// transaction. When that write fails as a whole (it is all or nothing),
    /// each drawer is written on its own, so one bad drawer costs itself, not
    /// the batch. Never throws.
    ///
    /// - Returns: each drawer whose rows are written with its span count, in
    ///   `live` order, and the drawers whose own write failed.
    static func writeSpanWrites(
        _ live: [StagedSpanWrite],
        writer: some SpanVectorWriter
    ) async -> (written: [(item: SpanDrawerItem, spans: Int)], failed: Int) {
        do {
            try await writer.writeSpanVectors(live.map(\.write))
            return (live.map { ($0.item, $0.write.spans.count) }, 0)
        } catch {
            if !live.isEmpty {
                log.warning("spanEncode: batch span write failed (\(error, privacy: .public)) — writing per drawer")
            }
        }
        var written: [(item: SpanDrawerItem, spans: Int)] = []
        var failed = 0
        for entry in live {
            do {
                try await writer.writeSpanVectors([entry.write])
                written.append((entry.item, entry.write.spans.count))
            } catch {
                failed += 1
                log.warning("spanEncode: drawer=\(entry.item.id, privacy: .public) error: \(error, privacy: .public)")
            }
        }
        return (written, failed)
    }
}
