// BulkEncoderWaitThreadFireTests.swift
//
// Integration group on purpose: the test calls the recording arm's fire, a
// stand-in for the timer, from a real plain OS thread, not a cooperative-pool
// thread, which is the point of it (the production timer, `dispatchArm`,
// fires off the pool).

import Foundation
import Testing
import CorpusKit
import GeniusLocusKitTestSupport
@testable import GeniusLocusKit

@Suite struct BulkEncoderWaitThreadFireTests {
    @Test func fireOnPlainThreadOverruns() async {
        let (load, release) = AsyncStream<Void>.makeStream()
        defer { release.finish() }
        let task = Task<(any SpanEncoder)?, Never> { for await _ in load {}; return nil }
        let arm = RecordingBulkEncoderArm()
        let wait = BulkEncoderWait(bound: .seconds(7), arm: arm.arm)
        let waiting = Task { await wait.outcome(of: task) }
        var entries = arm.entries.makeAsyncIterator()
        _ = await entries.next()
        Thread.detachNewThread { arm.fire() }
        if case .overran = await waiting.value {} else { Issue.record("expected overran") }
    }
}
