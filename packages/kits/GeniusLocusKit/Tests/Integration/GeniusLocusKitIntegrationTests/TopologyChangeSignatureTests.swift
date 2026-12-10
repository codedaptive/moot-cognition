// The eleven signature counts are audit, tunnels, KG facts, retired, endorsed,
// contested, proposed, superseded, withdrawn, nodes and tombstoned nodes.
// These tests exercise real in-memory estates and topology transitions.

import Foundation
import Testing
import LocusKit
import PersistenceKit
import PersistenceKitInMemory
import GeniusLocusKitTestSupport
@testable import GeniusLocusKit

// Node writes, drawer capture, stability and the closed handle are here; the tunnel, KG-fact and
// retired components are in TopologyChangeSignatureTests+Components.swift, the review counts in
// TopologyChangeSignatureTests+Review.swift, and the node-write enum and proposed-tunnel opener in
// TopologyChangeSignatureTestsSupport.swift.

@Suite("Topology-change signature")
struct TopologyChangeSignatureTests {
    let t0 = Date(timeIntervalSince1970: 1_750_000_000)

    @Test("empty estate signature includes the root node")
    func emptyEstateSignatureIncludesRoot() async throws {
        let (kit, handle) = try await openEstate(owner: "empty")
        let sig = try await kit.topologyChangeSignature(for: handle)
        #expect(sig == "0,0,0,0,0,0,0,0,0,1,0")
        try await kit.close(handle)
    }

    @Test("node write changes the signature", arguments: [
        (TopologySignatureNodeWrite.wing, 1, 0),
        (.room, 1, 0),
        (.chest, 1, 0),
        (.tombstoneRoom, 0, 1),
        (.reviveChest, 0, -1),
    ])
    func nodeWriteChangesSignature(_ write: TopologySignatureNodeWrite, nodeDelta: Int, tombstoneDelta: Int) async throws {
        let (kit, handle) = try await openEstate(owner: "node-write-\(write)")
        let estate = try await kit.estate(for: handle)
        let store = await estate.nodeStore
        let root = try #require(try await store.rootNode())
        let wing = try await store.createNode(displayName: "setup wing", parentId: root.id, now: t0)
        let room = try await store.createNode(displayName: "setup room", parentId: wing.id, now: t0)
        let chestName = NodeStore.chestName(lowKeyHex: String(repeating: "0", count: 128), hidden: false, ordinal: 0)
        if write == .reviveChest {
            let chest = try await store.createChest(roomId: room.id, name: chestName, now: t0)
            _ = try await store.tombstoneNode(id: chest.id, now: t0)
        }

        let before = try await kit.topologyChangeSignature(for: handle)
        switch write {
        case .wing:
            _ = try await store.createNode(displayName: "new wing", parentId: root.id, now: t0)
        case .room:
            _ = try await store.createNode(displayName: "new room", parentId: wing.id, now: t0)
        case .chest, .reviveChest:
            _ = try await store.createChest(roomId: room.id, name: chestName, now: t0)
        case .tombstoneRoom:
            _ = try await store.tombstoneNode(id: room.id, now: t0)
        }
        let after = try await kit.topologyChangeSignature(for: handle)
        #expect(after != before)
        let beforeParts = before.split(separator: ",")
        let parts = after.split(separator: ",")
        try #require(beforeParts.count == 11)
        try #require(parts.count == 11)
        #expect(parts[0] == beforeParts[0])
        #expect(try #require(Int(parts[9])) - #require(Int(beforeParts[9])) == nodeDelta)
        #expect(try #require(Int(parts[10])) - #require(Int(beforeParts[10])) == tombstoneDelta)
        try await kit.close(handle)
    }

    @Test("drawer capture advances audit component; tunnel and kgfact stay 0")
    func drawerCaptureAdvancesAuditComponent() async throws {
        let (kit, handle) = try await openEstate(owner: "drawer")
        let before = try await kit.topologyChangeSignature(for: handle)
        #expect(before == "0,0,0,0,0,0,0,0,0,1,0")

        _ = try await captureDrawer(kit, handle, tag: "alpha")

        let after = try await kit.topologyChangeSignature(for: handle)
        let parts = after.split(separator: ",")
        #expect(parts.count == 11,
            "signature must always have exactly eleven comma-separated counts")
        #expect(Int(parts[0])! > 0,
            "audit component must be positive after a drawer capture")
        #expect(parts[1] == "0",
            "tunnel component must remain 0 after drawer-only capture")
        #expect(parts[2] == "0",
            "kgfact component must remain 0 after drawer-only capture")
        #expect(after != before,
            "signature must differ after a drawer capture")
        try await kit.close(handle)
    }

    @Test("unchanged estate has a stable signature")
    func unchangedEstateSignsEqualTwice() async throws {
        let (kit, handle) = try await openEstate(owner: "unchanged")
        let first = try await kit.topologyChangeSignature(for: handle)
        let second = try await kit.topologyChangeSignature(for: handle)
        #expect(first == second)
        try await kit.close(handle)
    }

    @Test("closed handle signature is eleven zeros")
    func closedHandleSignatureIsZeroSentinel() async throws {
        let (kit, handle) = try await openEstate(owner: "closed")
        _ = try await captureDrawer(kit, handle, tag: "closed")
        let beforeClose = try await kit.topologyChangeSignature(for: handle)
        #expect(beforeClose != "0,0,0,0,0,0,0,0,0,0,0")
        try await kit.close(handle)
        let afterClose = try await kit.topologyChangeSignature(for: handle)
        #expect(afterClose == "0,0,0,0,0,0,0,0,0,0,0")
    }
}
