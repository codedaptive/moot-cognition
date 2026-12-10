import Testing
import CorpusKit
import GeniusLocusKitTestSupport
@testable import GeniusLocusKit

@Suite struct BulkEncoderWaitTests {
    @Test func liveBoundIsTwentyMinutes() {
        #expect(BulkEncoderWait.live.bound == .seconds(1200))
    }

    @Test func finishedPreservesEncoder() async {
        let encoder = ScriptedSpanEncoder()
        let task = Task<(any SpanEncoder)?, Never> { encoder }
        let wait = gatedBulkEncoderWait(bound: .seconds(7)).wait
        if case .finished(let result) = await wait.outcome(of: task) {
            #expect((result as? ScriptedSpanEncoder) === encoder)
        } else { Issue.record("expected finished encoder") }
    }

    @Test func finishedPreservesNil() async {
        let task = Task<(any SpanEncoder)?, Never> { nil }
        let wait = gatedBulkEncoderWait(bound: .seconds(7)).wait
        if case .finished(let result) = await wait.outcome(of: task) {
            #expect(result == nil)
        } else { Issue.record("expected finished nil") }
    }

    @Test func boundFiringFirstOverrunsAndReceivesBound() async {
        let (stream, gate) = AsyncStream<Void>.makeStream()
        defer { gate.finish() }
        let task = Task<(any SpanEncoder)?, Never> {
            for await _ in stream {}
            return nil
        }
        let gated = gatedBulkEncoderWait(bound: .seconds(37))
        let waiting = Task { await gated.wait.outcome(of: task) }
        var entries = gated.entries.makeAsyncIterator()
        _ = await entries.next()
        gated.overrun()
        if case .overran = await waiting.value {} else { Issue.record("expected overran") }
        #expect(gated.wait.bound == .seconds(37))
    }

    @Test func cancelledWaitReturnsCancelled() async {
        let (stream, gate) = AsyncStream<Void>.makeStream()
        defer { gate.finish() }
        let task = Task<(any SpanEncoder)?, Never> {
            for await _ in stream {}
            return nil
        }
        let gated = gatedBulkEncoderWait(bound: .seconds(9))
        let waiting = Task { await gated.wait.outcome(of: task) }
        var entries = gated.entries.makeAsyncIterator()
        _ = await entries.next()
        waiting.cancel()
        if case .cancelled = await waiting.value {} else { Issue.record("expected cancelled") }
    }

    @Test func armReceivesBoundOnceBeforeLoadCompletes() async {
        let (load, release) = AsyncStream<Void>.makeStream()
        let task = Task<(any SpanEncoder)?, Never> { for await _ in load {}; return nil }
        let arm = RecordingBulkEncoderArm()
        let wait = BulkEncoderWait(bound: .seconds(37), arm: arm.arm)
        let waiting = Task { await wait.outcome(of: task) }
        var entries = arm.entries.makeAsyncIterator()
        _ = await entries.next()
        #expect(arm.recordedDurations == [.seconds(37)])
        release.finish()
        if case .finished = await waiting.value {} else { Issue.record("expected finished") }
        #expect(arm.recordedDurations == [.seconds(37)])
    }

    @Test func finishedCancelsArmedTimerExactlyOnce() async {
        let (load, release) = AsyncStream<Void>.makeStream()
        let task = Task<(any SpanEncoder)?, Never> { for await _ in load {}; return nil }
        let arm = RecordingBulkEncoderArm()
        let wait = BulkEncoderWait(bound: .seconds(7), arm: arm.arm)
        let waiting = Task { await wait.outcome(of: task) }
        var entries = arm.entries.makeAsyncIterator()
        _ = await entries.next()
        release.finish()
        if case .finished = await waiting.value {} else { Issue.record("expected finished") }
        #expect(arm.cancelCount == 1)
    }

    @Test func overrunCancelsArmedTimerExactlyOnce() async {
        let (load, release) = AsyncStream<Void>.makeStream()
        defer { release.finish() }
        let task = Task<(any SpanEncoder)?, Never> { for await _ in load {}; return nil }
        let arm = RecordingBulkEncoderArm()
        let wait = BulkEncoderWait(bound: .seconds(7), arm: arm.arm)
        let waiting = Task { await wait.outcome(of: task) }
        var entries = arm.entries.makeAsyncIterator()
        _ = await entries.next()
        arm.fire()
        if case .overran = await waiting.value {} else { Issue.record("expected overran") }
        #expect(arm.cancelCount == 1)
    }

    @Test func cancellationCancelsArmedTimerExactlyOnce() async {
        let (load, release) = AsyncStream<Void>.makeStream()
        defer { release.finish() }
        let task = Task<(any SpanEncoder)?, Never> { for await _ in load {}; return nil }
        let arm = RecordingBulkEncoderArm()
        let wait = BulkEncoderWait(bound: .seconds(7), arm: arm.arm)
        let waiting = Task { await wait.outcome(of: task) }
        var entries = arm.entries.makeAsyncIterator()
        _ = await entries.next()
        waiting.cancel()
        if case .cancelled = await waiting.value {} else { Issue.record("expected cancelled") }
        #expect(arm.cancelCount == 1)
    }
}
