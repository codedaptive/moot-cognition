@testable import GeniusLocusKit

/// A wait whose timer the test fires: every arm yields one `entries` element,
/// and `overrun()` fires every timer armed and not yet cancelled.
public func gatedBulkEncoderWait(bound: Duration = .seconds(1200)) -> GatedBulkEncoderWait {
    let (entries, entry) = AsyncStream<Void>.makeStream()
    let (release, gate) = AsyncStream<Void>.makeStream()
    let wait = BulkEncoderWait(bound: bound) { _, fire in
        entry.yield(())
        let timer = Task {
            for await _ in release {}
            // A cancelled timer ends its loop early and must not fire.
            if !Task.isCancelled { fire() }
        }
        return { timer.cancel() }
    }
    return GatedBulkEncoderWait(wait: wait, entries: entries, release: gate)
}
