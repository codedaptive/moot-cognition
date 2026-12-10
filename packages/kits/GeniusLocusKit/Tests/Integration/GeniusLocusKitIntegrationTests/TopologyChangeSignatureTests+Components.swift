import Foundation
import Testing
import LocusKit
import PersistenceKit
import PersistenceKitInMemory
import GeniusLocusKitTestSupport
@testable import GeniusLocusKit

// TopologyChangeSignatureTests: tunnel-only, KG-fact-only and tunnel-retire writes, each moving its own component.

extension TopologyChangeSignatureTests {
    @Test("tunnel-only write advances tunnel component; audit component unchanged")
    func tunnelOnlyWriteAdvancesTunnelComponent() async throws {
        let (kit, handle) = try await openEstate(owner: "tunnel")

        let d1 = try await captureDrawer(kit, handle, tag: "d1")
        let d2 = try await captureDrawer(kit, handle, tag: "d2")

        let afterDrawers = try await kit.topologyChangeSignature(for: handle)
        let auditBeforeTunnel = Int(afterDrawers.split(separator: ",")[0])!

        _ = try await addTunnel(kit, handle, srcDrawerID: d1.id, tgtDrawerID: d2.id)

        let afterTunnel = try await kit.topologyChangeSignature(for: handle)
        let parts = afterTunnel.split(separator: ",")
        #expect(parts.count == 11)
        #expect(Int(parts[0])! == auditBeforeTunnel,
            "audit component must NOT change after a tunnel-only write")
        #expect(Int(parts[1])! == 1,
            "tunnel component must advance to 1 after one tunnel write")
        #expect(parts[2] == "0",
            "kgfact component must stay at 0")
        #expect(afterTunnel != afterDrawers,
            "composite signature must differ after a tunnel-only write")
        try await kit.close(handle)
    }

    @Test("KG-fact-only write advances kgfact component; audit component unchanged")
    func kgFactOnlyWriteAdvancesKGFactComponent() async throws {
        let (kit, handle) = try await openEstate(owner: "kgfact")

        _ = try await captureDrawer(kit, handle, tag: "base")

        let afterDrawer = try await kit.topologyChangeSignature(for: handle)
        let auditBeforeFact = Int(afterDrawer.split(separator: ",")[0])!

        _ = try await addKGFact(kit, handle)

        let afterFact = try await kit.topologyChangeSignature(for: handle)
        let parts = afterFact.split(separator: ",")
        #expect(parts.count == 11)
        #expect(Int(parts[0])! == auditBeforeFact,
            "audit component must NOT change after a KG-fact-only write")
        #expect(parts[1] == "0",
            "tunnel component must stay at 0")
        #expect(Int(parts[2])! == 1,
            "kgfact component must advance to 1 after one KG-fact write")
        #expect(afterFact != afterDrawer,
            "composite signature must differ after a KG-fact-only write")
        try await kit.close(handle)
    }

    @Test("retiring a tunnel changes the retired component")
    func retiredTunnelChangesSignature() async throws {
        let (kit, handle) = try await openEstate(owner: "retired")
        let a = try await captureDrawer(kit, handle, tag: "a")
        let b = try await captureDrawer(kit, handle, tag: "b")
        let tunnel = try await addTunnel(kit, handle, srcDrawerID: a.id, tgtDrawerID: b.id)
        let before = try await kit.topologyChangeSignature(for: handle)
        let estate = try await kit.estate(for: handle)
        try await estate.retireTunnel(id: tunnel.id, changedBy: "test", now: t0)
        let after = try await kit.topologyChangeSignature(for: handle)
        #expect(after != before)
        let parts = after.split(separator: ",")
        try #require(parts.count == 11)
        #expect(parts[1] == "1")
        #expect(parts[3] == "1")
        #expect(parts[4] == "0")
        #expect(parts[5] == "0")
        try await kit.close(handle)
    }

}
