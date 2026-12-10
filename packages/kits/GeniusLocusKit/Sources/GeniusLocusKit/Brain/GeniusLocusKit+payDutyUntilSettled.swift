import Foundation
import CorpusKitProviders
import LocusKit
import MootProductIdentity
import OSLog
import QueueKit
import SubstrateTypes

public extension GeniusLocusKit {
    /// The settle loop: enqueue and drain until the duty owes nothing or a
    /// batch pays nothing. Returns the units paid in total. `progress` sees
    /// every batch that ran, so a finisher can report each one. A stale
    /// handle (closed, never opened on this kit, or mid-close) throws
    /// `GeniusLocusKitError.estateNotOpen` before the first pass.
    @discardableResult
    func payDutyUntilSettled(
        _ kind: DutyKind, in handle: EstateHandle, now: Date,
        progress: (@Sendable (DutyDrainReport) -> Void)? = nil
    ) async throws -> Int {
        _ = try estate(for: handle)
        var total = 0
        // The loop's clock advances by every wait it sleeps, so a retry that
        // came due during the sleep is due on the next pass. `now` itself is
        // never re-read from the system clock inside the loop.
        var now = now
        // wait it out a few times before reading "held" as settled.
        var leaseWaits = 0
        while true {
            _ = try await enqueueDuty(kind, in: handle, now: now)
            let report = try await drainDuty(kind, in: handle, now: now)
            total += report.unitsPaid
            if report.jobsRun > 0 { progress?(report) }
            if report.leaseHeld && leaseWaits < Self.maxLeaseWaits {
                leaseWaits += 1
                let wait = DrainLease.defaultTTL + 1
                try await Task.sleep(for: .seconds(wait))
                now = now.addingTimeInterval(wait)
                continue
            }
            if report.jobsRun == 0 || !report.madeProgress {
                // Fact extraction schedules a short retry after a malformed
                // response. No progress plus something retrying is a wait,
                // not settlement; a blocked provider is not waited for.
                if kind == .factExtraction, let slept = try await waitForFactRetry(handle, now: now) {
                    now = now.addingTimeInterval(slept)
                    continue
                }
                return total
            }
            if kind == .retrainBasis || kind == .factsBackfill { return total }
            if report.remainingDebt == 0 { return total }
        }
    }

    /// The seconds slept out to the earliest scheduled retry, measured from
    /// the loop's `now`. Called only when a batch made no progress, so
    /// whatever counts as runnable could not move this pass; if something is
    /// retrying, the pass is a wait, not settlement. Nil when nothing is
    /// retrying or the wait would exceed `maxRetryWaitSeconds` (a malformed
    /// response retries at 30 s; longer backoffs mean provider trouble and
    /// the finisher exits instead). Zero when the retry is already due.
    private static let maxRetryWaitSeconds: TimeInterval = 120
    /// How many lease TTLs a settle loop waits for another drainer's lease to
    /// clear (a dead holder's lease clears after one).
    private static let maxLeaseWaits = 4
    private func waitForFactRetry(_ handle: EstateHandle, now: Date) async throws -> TimeInterval? {
        let status = try await factExtractionWorkStatus(handle, now: now)
        guard status.retrying > 0, let at = status.nextRetryAt else { return nil }
        let wait = at.timeIntervalSince(now)
        guard wait > 0 else { return 0 }
        guard wait <= Self.maxRetryWaitSeconds else { return nil }
        try await Task.sleep(for: .seconds(wait + 1))
        return wait + 1
    }
}
