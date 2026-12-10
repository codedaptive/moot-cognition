// runRetrainBasisDuty.swift
//
// The one claim/drain sequence behind both corpus basis retrain adapters,
// `EstateCorpusGrowthProbe.reindex(now:)` and
// `EstateThetaBasisRetrainHook.retrain(now:)`: one `enqueueDuty` and one
// `drainDuty` of GLK's retrain-basis duty, then the caller's log line for the
// drain's outcome. The callers differ only in their log texts.

import Foundation
import GeniusLocusKit
import OSLog

/// Pay GLK's retrain-basis duty for `handle` once and log the outcome.
///
/// The log texts are interpolated `.public` so each rendered line reads
/// exactly as the caller's own literal would.
///
/// - Parameters:
///   - kit: The GeniusLocusKit actor that owns the estate registry.
///   - handle: The estate whose Corpus basis is retrained.
///   - now: Deterministic timestamp from the caller.
///   - log: The caller's logger.
///   - prefix: The log prefix (`auto-reindex`, `theta-retrain`).
///   - retrained: The completed-line sentence (`corpus retrained`,
///     `corpus basis retrained`).
/// - Returns: `false` when another process holds the claim lease or no retrain
///   job ran; otherwise whether the drain paid a unit (a completed retrain).
/// - Throws: what `enqueueDuty` throws, or what `drainDuty` throws before
///   claiming (`estateNotOpen` for a stale handle from either, or a failed
///   claim; nothing runs), or what `drainDuty` rethrows from the retrain
///   after completing its job with concerns.
func runRetrainBasisDuty(
    kit: GeniusLocusKit,
    handle: EstateHandle,
    now: Date,
    log: Logger,
    prefix: String,
    retrained: String
) async throws -> Bool {
    try await kit.enqueueDuty(.retrainBasis, in: handle, now: now)
    let report = try await kit.drainDuty(.retrainBasis, in: handle, now: now)
    if report.leaseHeld {
        log.info(
            "\(prefix, privacy: .public): skipped for estate \(handle.estateUUID, privacy: .public): another process holds the retrain-basis claim lease; baseline not advanced"
        )
        return false
    }
    guard report.jobsRun > 0 else {
        log.info(
            "\(prefix, privacy: .public): no retrain job ran for estate \(handle.estateUUID, privacy: .public); baseline not advanced"
        )
        return false
    }
    let completed = report.unitsPaid > 0
    log.info(
        "\(prefix, privacy: .public): \(retrained, privacy: .public) for estate \(handle.estateUUID, privacy: .public) (completed: \(completed, privacy: .public))"
    )
    return completed
}
