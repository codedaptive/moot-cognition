@testable import GeniusLocusKit

public struct GatedBulkEncoderWait: Sendable {
    public let wait: BulkEncoderWait
    public let entries: AsyncStream<Void>
    private let release: AsyncStream<Void>.Continuation

    init(wait: BulkEncoderWait, entries: AsyncStream<Void>, release: AsyncStream<Void>.Continuation) {
        self.wait = wait
        self.entries = entries
        self.release = release
    }

    public func overrun() { release.finish() }
}
