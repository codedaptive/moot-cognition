import Foundation
import Testing
import LocusKit
import PersistenceKit
import PersistenceKitInMemory
import GeniusLocusKitTestSupport
@testable import GeniusLocusKit

// Shared setup for the TopologyChangeSignatureTests suite: the node writes the parameterized test runs
// and the proposed-tunnel opener the review-count tests use.

enum TopologySignatureNodeWrite {
    case wing, room, chest, tombstoneRoom, reviveChest
}

extension TopologyChangeSignatureTests {
    func proposedTunnel(owner: String) async throws -> (GeniusLocusKit, EstateHandle, String) {
        let (kit, handle, _, vectors) = try await makeKit(owner: owner)
        _ = try await plant("the api timeout is 30 seconds", kit: kit, handle: handle, vectorStore: vectors)
        _ = try await plant("the api timeout is 90 seconds", kit: kit, handle: handle, vectorStore: vectors)
        let report = try await kit.proposeConflictTunnels(in: handle, now: t0)
        return (kit, handle, try #require(report.proposedTier3IDs.first))
    }
}
