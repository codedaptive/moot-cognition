// GLKDormantSurfacesTests+Reads.swift
// GLKDormantSurfacesTests: temporal reads and the maintenance-accessor bundle (suite declared in GLKDormantSurfacesTests.swift).

import Testing
import SubstrateTypes
import SubstrateML
import Foundation
import LocusKit
import PersistenceKit
import PersistenceKitInMemory
@testable import GeniusLocusKit

extension GLKDormantSurfacesTests {
    // MARK: - Temporal reads (forwarding only — full coverage is in LocusKit tests)

    @Test("glkFingerprintsCaptured: estateNotOpen for closed handle")
    func fingerprintsCapturedUnknownHandle() async throws {
        let (kit, handle) = try await makeKit()
        try await kit.close(handle)
        do {
            _ = try await kit.glkFingerprintsCaptured(in: handle, window: Date()...Date())
            Issue.record("Expected estateNotOpen to be thrown")
        } catch let err as GeniusLocusKitError {
            if case .estateNotOpen = err { /* expected */ }
            else { Issue.record("Wrong error type: \(err)") }
        }
    }

    @Test("glkFingerprintBitSeries: estateNotOpen for closed handle")
    func fingerprintBitSeriesUnknownHandle() async throws {
        let (kit, handle) = try await makeKit()
        try await kit.close(handle)
        do {
            _ = try await kit.glkFingerprintBitSeries(
                in: handle, bit: 0,
                bucketSeconds: 60, bucketCount: 1,
                endingAt: Date())
            Issue.record("Expected estateNotOpen to be thrown")
        } catch let err as GeniusLocusKitError {
            if case .estateNotOpen = err { /* expected */ }
            else { Issue.record("Wrong error type: \(err)") }
        }
    }

    // MARK: - Maintenance-accessor bundle (board items 4b/4d)

    private func captureFrame(content: String, room: String) -> CaptureFrame {
        CaptureFrame(
            content: content,
            channel: .typed,
            room: room,
            latticeAnchor: .udc("004"),
            addedBy: "dormant-surfaces-tests",
            embeddingModelID: "model-v1"
        )
    }

    @Test("allDrawers(in:limit:) caps the read; nil reads the full corpus")
    func allDrawersBoundedCapsTheRead() async throws {
        let (kit, handle) = try await makeKit()
        for i in 0..<5 {
            _ = try await kit.capture(handle, captureFrame(content: "c\(i)", room: "study"), now: Self.captureNow.addingTimeInterval(TimeInterval(i)))
        }
        let two = try await kit.allDrawers(in: handle, limit: 2)
        #expect(two.count == 2, "limit caps the read at 2 rows")
        let all = try await kit.allDrawers(in: handle, limit: nil)
        #expect(all.count == 5, "nil reads the full corpus")
    }

    @Test("allDrawers(in:limit:): estateNotOpen for closed handle")
    func allDrawersBoundedUnknownHandle() async throws {
        let (kit, handle) = try await makeKit()
        try await kit.close(handle)
        do {
            _ = try await kit.allDrawers(in: handle, limit: 1)
            Issue.record("Expected estateNotOpen to be thrown")
        } catch let err as GeniusLocusKitError {
            if case .estateNotOpen = err { /* expected */ }
            else { Issue.record("Wrong error type: \(err)") }
        }
    }

    @Test("roomLevelFingerprints(in:) returns a real aggregate after capture")
    func roomLevelFingerprintsReturnsAggregate() async throws {
        let (kit, handle) = try await makeKit()
        _ = try await kit.capture(handle, captureFrame(content: "alpha", room: "study"), now: Self.captureNow)
        let entries = try await kit.roomLevelFingerprints(in: handle)
        #expect(!entries.isEmpty, "a captured drawer populates a room-level fingerprint")
        let study = entries.first { $0.room == "study" }
        #expect(study != nil, "the captured room appears as a container")
    }

    @Test("roomLevelFingerprints(in:): estateNotOpen for closed handle")
    func roomLevelFingerprintsUnknownHandle() async throws {
        let (kit, handle) = try await makeKit()
        try await kit.close(handle)
        do {
            _ = try await kit.roomLevelFingerprints(in: handle)
            Issue.record("Expected estateNotOpen to be thrown")
        } catch let err as GeniusLocusKitError {
            if case .estateNotOpen = err { /* expected */ }
            else { Issue.record("Wrong error type: \(err)") }
        }
    }
}
