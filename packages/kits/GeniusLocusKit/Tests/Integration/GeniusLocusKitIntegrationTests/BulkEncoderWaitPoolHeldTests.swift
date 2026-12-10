import Foundation
import Testing
import CorpusKit
@testable import GeniusLocusKit

private final class PoolHold: @unchecked Sendable {
    private let lock = NSLock()
    private let semaphore = DispatchSemaphore(value: 0)
    private let allEntered = DispatchSemaphore(value: 0)
    private let count: Int
    private var entered = 0
    private var released = false
    private var firedDuringHold = false
    private let loadGate: AsyncStream<Void>.Continuation

    init(count: Int, loadGate: AsyncStream<Void>.Continuation) {
        self.count = count
        self.loadGate = loadGate
    }

    func hold() {
        let last = lock.withLock {
            entered += 1
            return entered == count
        }
        if last { allEntered.signal() }
        semaphore.wait()
        loadGate.finish()
    }

    func fire(_ resolve: @Sendable () -> Void) {
        _ = allEntered.wait(timeout: .now() + 30)
        lock.withLock { firedDuringHold = entered == count && !released }
        resolve()
        release()
    }

    func release() {
        let shouldRelease = lock.withLock {
            if released { return false }
            released = true
            return true
        }
        if shouldRelease {
            for _ in 0..<count { semaphore.signal() }
        }
    }

    var firedWhileHeld: Bool { lock.withLock { firedDuringHold } }
}

@Suite struct BulkEncoderWaitPoolHeldTests {
    @Test func boundFiresWhileCooperativePoolIsHeld() async {
        // Isolated in an exit test: the pool hold must not be starved by other suites.
        await #expect(processExitsWith: .success) {
            let (load, loadGate) = AsyncStream<Void>.makeStream()
            let loadTask = Task<(any SpanEncoder)?, Never> {
                for await _ in load {}
                return nil
            }
            let count = ProcessInfo.processInfo.activeProcessorCount
            let hold = PoolHold(count: count, loadGate: loadGate)
            let (armed, armSignal) = AsyncStream<Void>.makeStream()
            let production = BulkEncoderWait.dispatch(bound: .milliseconds(100))
            let wait = BulkEncoderWait(bound: production.bound, arm: { duration, fire in
                armSignal.yield(())
                return production.arm(duration) { hold.fire(fire) }
            })
            let waiting = Task { await wait.outcome(of: loadTask) }
            var arms = armed.makeAsyncIterator()
            _ = await arms.next()
            // Fill the cooperative pool: a watchdog needing a pool thread cannot fire.
            Thread.detachNewThread {
                _ = DispatchSemaphore(value: 0).wait(timeout: .now() + 30)
                hold.release()
            }
            for _ in 0..<count { Task.detached { hold.hold() } }
            let outcome = await waiting.value
            hold.release()
            loadGate.finish()
            guard case .overran = outcome, hold.firedWhileHeld else { exit(EXIT_FAILURE) }
            exit(EXIT_SUCCESS)
        }
    }
}
