// BulkEncoderWait.swift
//
// How long a bulk-lane request waits for the bulk span encoder's load
// (`spanEncoder(for:lane:wait:)`). The load runs CorpusKit calls that cannot
// be cancelled, so the wait races the load against a timer and leaves the
// load task running when the timer wins.

import CorpusKit
import Dispatch

/// The bounded wait on a bulk encoder load.
package struct BulkEncoderWait: Sendable {
    /// How a bulk-lane wait for an encoder load ended.
    enum Outcome: Sendable {
        /// The load returned first: its encoder, or `nil` for a failed load.
        case finished((any SpanEncoder)?)
        /// The bound passed first; the load may still be running.
        case overran
        /// The waiting task was cancelled before either finished.
        case cancelled
    }

    /// Schedules `fire` to run once after a duration and returns the cancel
    /// that stops it from running.
    package typealias Arm = @Sendable (Duration, @escaping @Sendable () -> Void) -> @Sendable () -> Void

    /// How long a waiter gives the load.
    let bound: Duration
    /// The timer the bound is measured on.
    let arm: Arm

    package init(bound: Duration, arm: @escaping Arm) {
        self.bound = bound
        self.arm = arm
    }

    /// The production wait: 1200 s on a Dispatch timer. CorpusKit bounds
    /// each Core AI unit attempt at 180 s, and a load walks at most three
    /// engine tries (`EngineLoadPolicy.live`: 3 tries, backoff 0.5 s then
    /// 1.5 s), then the GPU, then the CPU (`ComputePlacement.Unit
    /// .fallbackOrder`): about 902 s at worst. 1200 s sits above that, so GLK
    /// never abandons a load CorpusKit would still finish, and ends only a
    /// wait CorpusKit's own bounds could not end (a load stuck outside a
    /// Core AI call).
    static let live = dispatch(bound: .seconds(1200))

    /// A wait of `bound` on the Dispatch timer: the production construction.
    static func dispatch(bound: Duration) -> BulkEncoderWait {
        BulkEncoderWait(bound: bound, arm: dispatchArm)
    }

    /// Fires on a Dispatch timer, never `Task.sleep`: the wedge this bound
    /// guards is synchronous calls filling the cooperative pool, and a
    /// watchdog that needs a cooperative thread to fire cannot fire then.
    /// The handler runs on `timerQueue`.
    static let dispatchArm: Arm = { duration, fire in
        let timer = DispatchSource.makeTimerSource(queue: timerQueue)
        let (seconds, attoseconds) = duration.components
        timer.schedule(deadline: .now() + Double(seconds) + Double(attoseconds) * 1e-18)
        timer.setEventHandler(handler: fire)
        timer.resume()
        return { timer.cancel() }
    }

    /// A private serial queue, not a global one: a private queue is
    /// overcommit, so Dispatch starts a thread for it even when as many
    /// threads as there are CPUs are held, while a global queue's handler
    /// can wait behind them.
    private static let timerQueue = DispatchQueue(label: "GeniusLocusKit.BulkEncoderWait.timer")

    /// Race `task`'s value against the bound: the load returning first is
    /// `.finished`, the timer firing first is `.overran`, and this wait being
    /// cancelled is `.cancelled`. The timer is armed before the first
    /// suspension and its cancel runs once on every exit. `task` is never
    /// cancelled here: a stuck load cannot be stopped, and a waiter that
    /// joins it later may still get its encoder.
    func outcome(of task: Task<(any SpanEncoder)?, Never>) async -> Outcome {
        // The first outcome yielded is the one read; later ones are dropped.
        let (outcomes, resolve) = AsyncStream<Outcome>.makeStream(
            bufferingPolicy: .bufferingOldest(1))
        // The timer resolves on its own thread: no task, so no cooperative thread, is needed to overrun.
        let cancelTimer = arm(bound) { resolve.yield(.overran) }
        defer { cancelTimer() }
        Task { resolve.yield(.finished(await task.value)) }
        for await outcome in outcomes { return outcome }
        return .cancelled
    }
}
