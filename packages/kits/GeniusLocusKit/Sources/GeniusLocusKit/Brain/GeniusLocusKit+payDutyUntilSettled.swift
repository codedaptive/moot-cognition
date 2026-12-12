import Foundation
import CorpusKitProviders
import LocusKit
import MootProductIdentity
import OSLog
import QueueKit
import SubstrateTypes

public extension GeniusLocusKit {
    /// The settle loop: enqueue and drain until the duty owes nothing, or a
    /// batch makes no progress and, for fact extraction, no retry is due
    /// within 120 s. `retrainBasis` and `factsBackfill` stop after any
    /// progress; a held lease is waited out first, up to four times.
    /// Returns the units paid in total. `progress` sees
    /// every batch that ran, so a finisher can report each one. `clock`, when
    /// given, supplies the instant of every pass after the first and of the
    /// fact-retry wait, so time spent in a batch counts toward a due retry;
    /// the loop never reads the system clock itself. A stale handle (closed,
    /// never opened on this kit, or mid-close) throws
    /// `GeniusLocusKitError.estateNotOpen` before the first pass.
    @discardableResult
    func payDutyUntilSettled(
        _ kind: DutyKind, in handle: EstateHandle, now: Date,
        progress: (@Sendable (DutyDrainReport) -> Void)? = nil,
        clock: (@Sendable () -> Date)? = nil
    ) async throws -> Int {
        _ = try estate(for: handle)
        var total = 0
        // The first pass runs at `now`. Each later pass reads `clock()` at its
        // top; without a clock, `now` advances by every wait the loop sleeps,
        // so a retry that came due during the sleep is due on the next pass.
        var now = now
        // Seconds slept since the previous pass; nil before the first pass.
        var slept: TimeInterval?
        // wait it out a few times before reading "held" as settled.
        var leaseWaits = 0
        while true {
            if let slept { now = clock?() ?? now.addingTimeInterval(slept) }
            _ = try await enqueueDuty(kind, in: handle, now: now)
            let report = try await drainDuty(kind, in: handle, now: now)
            total += report.unitsPaid
            if report.jobsRun > 0 { progress?(report) }
            switch try await settleStep(after: report, of: kind, in: handle, now: now,
                                        leaseWaits: &leaseWaits, clock: clock) {
            case .settled: return total
            case .again(let seconds): slept = seconds
            }
        }
    }
}

/// What the settle loop does after a pass.
private enum SettleStep {
    case settled
    /// Run another pass; the seconds the step slept before it.
    case again(slept: TimeInterval)
}

extension GeniusLocusKit {
    /// How many lease TTLs a settle loop waits for another drainer's lease to
    /// clear (a dead holder's lease clears after one).
    private static let maxLeaseWaits = 4
    /// The longest retry wait a settle loop sleeps out. A malformed response
    /// retries at 30 s; longer backoffs mean provider trouble and the
    /// finisher exits instead.
    private static let maxRetryWaitSeconds: TimeInterval = 120

    /// Decides, and sleeps out, what follows one pass of the settle loop.
    private func settleStep(
        after report: DutyDrainReport, of kind: DutyKind, in handle: EstateHandle, now: Date,
        leaseWaits: inout Int, clock: (@Sendable () -> Date)?
    ) async throws -> SettleStep {
        if report.leaseHeld && leaseWaits < Self.maxLeaseWaits {
            leaseWaits += 1
            let wait = DrainLease.defaultTTL + 1
            try await Task.sleep(for: .seconds(wait))
            return .again(slept: wait)
        }
        if report.jobsRun == 0 || !report.madeProgress {
            // Fact extraction schedules a short retry after a malformed
            // response. No progress plus something retrying is a wait,
            // not settlement; a blocked provider is not waited for.
            guard kind == .factExtraction,
                  let slept = try await waitForFactRetry(handle, now: now, clock: clock)
            else { return .settled }
            return .again(slept: slept)
        }
        if kind == .retrainBasis || kind == .factsBackfill || report.remainingDebt == 0 { return .settled }
        return .again(slept: 0)
    }

    /// The seconds slept out to the earliest scheduled retry. Called only when
    /// a batch made no progress, so whatever counts as runnable could not move
    /// this pass; if something is retrying, the pass is a wait, not
    /// settlement. The status is read at the pass's `now`, the instant the
    /// drain ran: a retry counts only while it is due after that instant, so
    /// a later instant would hide one that came due during the batch. The
    /// wait is measured from `clock()` when given, else from `now`. Nil when
    /// nothing is retrying or the wait would exceed `maxRetryWaitSeconds`.
    /// Zero, with no sleep, when the retry is already due.
    private func waitForFactRetry(
        _ handle: EstateHandle, now: Date, clock: (@Sendable () -> Date)?
    ) async throws -> TimeInterval? {
        let status = try await factExtractionWorkStatus(handle, now: now)
        guard status.retrying > 0, let at = status.nextRetryAt else { return nil }
        let wait = at.timeIntervalSince(clock?() ?? now)
        guard wait > 0 else { return 0 }
        guard wait <= Self.maxRetryWaitSeconds else { return nil }
        try await Task.sleep(for: .seconds(wait + 1))
        return wait + 1
    }
}
