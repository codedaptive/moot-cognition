// RecipeEstateReadsFake+Signals.swift
//
// The fake's apriori, fingerprint, event-lag, drawer-scan, calibration and
// signal verbs: each records its call, then answers from its script or throws
// FakeUnscripted.

import Foundation
@testable import GeniusLocusKit
import LocusKit
import SubstrateML
import SubstrateTypes
@testable import CognitionKit

extension RecipeEstateReadsFake {
    func mineAprioriRules(estate: EstateHandle, thresholds: AprioriThresholds) async throws -> [AprioriRule] {
        calls.append("mineAprioriRules: \(estate.estateUUID) \(thresholds)")
        guard let apriori else { throw FakeUnscripted(verb: "mineAprioriRules") }
        return try await apriori(estate, thresholds)
    }

    func glkFingerprintsCaptured(in handle: EstateHandle, window: ClosedRange<Date>) async throws -> [Fingerprint256] {
        calls.append("glkFingerprintsCaptured: \(handle.estateUUID) \(window)")
        guard let fingerprints else { throw FakeUnscripted(verb: "glkFingerprintsCaptured") }
        return try await fingerprints(handle, window)
    }

    func glkFingerprintBitSeries(in handle: EstateHandle, bit: Int, bucketSeconds: Int, bucketCount: Int, endingAt: Date) async throws -> [Bool] {
        calls.append("glkFingerprintBitSeries: \(handle.estateUUID) \(bit) \(bucketSeconds) \(bucketCount) \(endingAt)")
        guard let bitSeries else { throw FakeUnscripted(verb: "glkFingerprintBitSeries") }
        return try await bitSeries(handle, bit, bucketSeconds, bucketCount, endingAt)
    }

    func glkEventLagPairs(in handle: EstateHandle, window: ClosedRange<Date>, lagBuckets: [Int], allowedRowIDs: Set<String>?) async throws -> [TemporalAuditEntry] {
        calls.append("glkEventLagPairs: \(handle.estateUUID) \(window) \(lagBuckets) \(String(describing: allowedRowIDs))")
        guard let lagPairs else { throw FakeUnscripted(verb: "glkEventLagPairs") }
        return try await lagPairs(handle, window, lagBuckets, allowedRowIDs)
    }

    func glkDrawerIDsForEventTimeWindow(in handle: EstateHandle, window: ClosedRange<Date>) async throws -> Set<String> {
        calls.append("glkDrawerIDsForEventTimeWindow: \(handle.estateUUID) \(window)")
        guard let windowIDs else { throw FakeUnscripted(verb: "glkDrawerIDsForEventTimeWindow") }
        return try await windowIDs(handle, window)
    }

    func allDrawers(in handle: EstateHandle, hydrationLevel: HydrationLevel, limit: Int?) async throws -> [Drawer] {
        calls.append("allDrawers: \(handle.estateUUID) \(hydrationLevel) \(String(describing: limit))")
        guard let drawers else { throw FakeUnscripted(verb: "allDrawers") }
        return try await drawers(handle, hydrationLevel, limit)
    }

    func glkCalibrationCurve(for handle: EstateHandle, modelID: String) async throws -> MatrixCalibrationCurve? {
        calls.append("glkCalibrationCurve: \(handle.estateUUID) \(modelID)")
        guard let calibration else { throw FakeUnscripted(verb: "glkCalibrationCurve") }
        return try await calibration(handle, modelID)
    }

    func querySignal(_ handle: EstateHandle, _ request: SignalReadRequest) async throws -> SignalReadResult {
        calls.append("querySignal: \(handle.estateUUID) \(request)")
        guard let signal else { throw FakeUnscripted(verb: "querySignal") }
        return try await signal(handle, request)
    }
}
