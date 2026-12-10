import Foundation
import Testing
import LocusKit
import PersistenceKit
import PersistenceKitInMemory
import GeniusLocusKitTestSupport
@testable import GeniusLocusKit

// TopologyChangeSignatureTests: endorsement, contested and withdrawn counts on a proposed tunnel.

extension TopologyChangeSignatureTests {
    @Test("first endorsement changes endorsed count")
    func firstEndorsementChangesSignature() async throws {
        let (kit, handle, id) = try await proposedTunnel(owner: "signature-endorse")
        let before = try await kit.topologyChangeSignature(for: handle)
        _ = try await kit.endorseTunnel(in: handle, tunnelID: id, endorserID: "reviewer-a", tierLens: .lexicalValue, now: t0)
        let after = try await kit.topologyChangeSignature(for: handle)
        #expect(after != before)
        let parts = after.split(separator: ",")
        try #require(parts.count == 11)
        #expect(parts[4] == "1")
        #expect(parts[5] == "0")
        #expect(parts[6] == "1")
        #expect(parts[8] == "0")
        try await kit.close(handle)
    }

    @Test("objection after endorsement changes contested count")
    func objectionAfterEndorsementChangesSignature() async throws {
        let (kit, handle, id) = try await proposedTunnel(owner: "signature-contested")
        _ = try await kit.endorseTunnel(in: handle, tunnelID: id, endorserID: "reviewer-a", tierLens: .lexicalValue, now: t0)
        let before = try await kit.topologyChangeSignature(for: handle)
        _ = try await kit.objectToTunnel(in: handle, tunnelID: id, reviewerID: "reviewer-b", tierLens: .lexicalValue, now: t0)
        let after = try await kit.topologyChangeSignature(for: handle)
        #expect(after != before)
        let parts = after.split(separator: ",")
        try #require(parts.count == 11)
        #expect(parts[4] == "1")
        #expect(parts[5] == "1")
        #expect(parts[6] == "1")
        #expect(parts[8] == "0")
        try await kit.close(handle)
    }

    @Test("objection without endorsement changes withdrawn count")
    func objectionWithoutEndorsementChangesSignature() async throws {
        let (kit, handle, id) = try await proposedTunnel(owner: "signature-withdrawn")
        let before = try await kit.topologyChangeSignature(for: handle)
        _ = try await kit.objectToTunnel(in: handle, tunnelID: id, reviewerID: "reviewer-b", tierLens: .lexicalValue, now: t0)
        let after = try await kit.topologyChangeSignature(for: handle)
        #expect(after != before)
        let parts = after.split(separator: ",")
        try #require(parts.count == 11)
        #expect(parts[4] == "0")
        #expect(parts[5] == "0")
        #expect(parts[6] == "0")
        #expect(parts[8] == "1")
        try await kit.close(handle)
    }

}
