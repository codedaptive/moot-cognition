import Foundation

public final class RecordingBulkEncoderArm: @unchecked Sendable {
    private let lock = NSLock()
    private var durations: [Duration] = []
    private var cancellations = 0
    private var callback: (@Sendable () -> Void)?
    public let entries: AsyncStream<Void>
    private let signal: AsyncStream<Void>.Continuation

    public init() {
        (entries, signal) = AsyncStream<Void>.makeStream()
    }

    public func arm(_ duration: Duration, _ fire: @escaping @Sendable () -> Void) -> @Sendable () -> Void {
        lock.withLock {
            durations.append(duration)
            callback = fire
        }
        signal.yield(())
        return { [self] in lock.withLock { cancellations += 1 } }
    }

    public func fire() {
        let fire = lock.withLock { callback }
        fire?()
    }

    public var recordedDurations: [Duration] { lock.withLock { durations } }
    public var cancelCount: Int { lock.withLock { cancellations } }
}
