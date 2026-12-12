// EstateCloseStaleHandleVerbTests.swift
// T5: verbs on a closed handle raise estateNotOpen. Design notes are in
// EstateCloseStorageTests.swift.

import Testing
import Foundation
import LocusKit
import GeniusLocusKitTestSupport
@testable import GeniusLocusKit

// MARK: - T5: stale-handle error after close

/// T5 — All verb calls on a closed handle must raise `.estateNotOpen`.
/// Verifies that no verb leaks through the guard after storage has been closed.
@Suite("close() — stale-handle verb error", .scratchDirectory)
struct EstateCloseStaleHandleVerbTests {
    private static let captureNow = Date(timeIntervalSince1970: 1_709_618_828)

    @Test
    func captureOnClosedHandleRaisesEstateNotOpen() async throws {
        let kit = GeniusLocusKit()
        let storage = makeInMemoryStorage()
        let params = EstateProvisionParams(
            estateName: "StaleHandleVerbTest",
            kind: .locusOnly,
            zoomWindowLow: 0,
            zoomWindowHigh: 5,
            frameworkProfile: "P",
            syncMode: .none,
            lifetime: .ephemeral
        )
        let handle = try await kit.provision(newDatabase: try await newEstateDatabase(storage), storage: storage, owner: closeStorageTestOwner, params: params, now: Self.captureNow)
        try await kit.close(handle)

        // capture must raise estateNotOpen on the closed handle.
        let frame = CaptureFrame(
            content: "test content",
            channel: .typed,
            room: "test-room",
            latticeAnchor: .udc("000"),
            addedBy: "test-agent",
            embeddingModelID: "test-model"
        )
        let thrown = await #expect(throws: (any Error).self) {
            try await kit.capture(handle, frame, now: Self.captureNow)
        }
        // The error must indicate the estate is not open.
        if let glkErr = thrown as? GeniusLocusKitError,
           case .estateNotOpen(let uuid) = glkErr {
            #expect(uuid == handle.estateUUID)
        } else {
            Issue.record("expected GeniusLocusKitError.estateNotOpen, got \(String(describing: thrown))")
        }
    }

    @Test
    func estateForOnClosedHandleRaisesEstateNotOpen() async throws {
        let kit = GeniusLocusKit()
        let storage = makeInMemoryStorage()
        let params = EstateProvisionParams(
            estateName: "StaleEstateForTest",
            kind: .locusOnly,
            zoomWindowLow: 0,
            zoomWindowHigh: 5,
            frameworkProfile: "P",
            syncMode: .none,
            lifetime: .ephemeral
        )
        let handle = try await kit.provision(newDatabase: try await newEstateDatabase(storage), storage: storage, owner: closeStorageTestOwner, params: params, now: Self.captureNow)
        try await kit.close(handle)

        let thrown = await #expect(throws: GeniusLocusKitError.self) {
            try await kit.estate(for: handle)
        }
        if case .estateNotOpen(let uuid)? = thrown {
            #expect(uuid == handle.estateUUID)
        } else {
            Issue.record("expected .estateNotOpen, got \(String(describing: thrown))")
        }
    }
}
