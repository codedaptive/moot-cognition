import Foundation
import Testing
import LocusKit
import PersistenceKit
import PersistenceKitInMemory
@testable import GeniusLocusKit

// A pending room rollup is recovered at wiring and stamped with the caller's
// instant. InMemory storage, no SQLite: the unit twin of
// rust/tests/wire_corpus_rollup_recovery.rs.
@Suite
struct WireCorpusRollupRecoveryTests {
    @Test
    func pendingRollupRecoveryStampsTheCallersInstant() async throws {
        let t0 = Date(timeIntervalSince1970: 1_600_000_000)
        let storage = InMemoryStorage(configuration: EstateConfiguration(
            estateID: UUID(), backend: .inMemory))
        let owner = OwnerCredentials(ownerIdentifier: "rollup-recovery")
        _ = try await LocusKit.Estate.create(storage: storage, owner: owner, now: t0)
        let kit = GeniusLocusKit()
        let handle = try await kit.open(storage: storage, owner: owner, now: t0)
        let estate = try await kit.estate(for: handle)

        for (wing, room) in [("Science", "Lab"), ("Arts", "Studio")] {
            _ = try await estate.capture(
                LocusKit.CaptureFrame(content: "seed drawer", channel: .typed, room: room,
                                      latticeAnchor: .udc("001"), addedBy: "rollup-recovery",
                                      embeddingModelID: "test-model", wing: wing), now: t0)
        }
        try await estate.setMeta(key: GeniusLocusKit.roomRollupPendingMetaKey, value: "1")
        try await EstateFormatStore(storage: storage).stamp(.current, now: t0)

        try await kit.wireGLKSubstores(
            for: handle, backingStorage: storage, embeddingModels: [.deterministic],
            now: Date(timeIntervalSince1970: 1_700_000_000))

        #expect(try await estate.meta(key: GeniusLocusKit.roomRollupPendingMetaKey) == "0")
        let nodes = try await storage.rowStore.query(
            table: "nodes", where: nil, orderBy: [], limit: nil, offset: nil)
        #expect(nodes.contains { $0["depth"] == .int(0) })
        #expect(nodes.contains { $0["depth"] == .int(1) })
        #expect(nodes.contains { $0["depth"] == .int(2) })
        for node in nodes {
            #expect(node["updated_at"] == .timestamp(Date(timeIntervalSince1970: 1_700_000_000)),
                    "node was not stamped with the wiring instant: \(node)")
        }
        try await kit.close(handle)
    }
}
