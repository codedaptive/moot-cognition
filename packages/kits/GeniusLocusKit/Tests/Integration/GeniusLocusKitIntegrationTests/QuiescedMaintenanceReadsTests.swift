import Testing
@testable import GeniusLocusKit
import GeniusLocusKitTestSupport

@Suite struct QuiescedMaintenanceReadsTests {
    private func checkQuiesced(
        draining: Bool = false,
        _ read: (GeniusLocusKit, EstateHandle) async throws -> Void
    ) async throws {
        let (kit, handle, _, _) = try await makeKit(owner: "quiesced-maintenance-reads")
        if draining {
            await kit.forceMountState(.draining, for: handle)
        } else {
            try await kit.quiesce(handle)
        }
        let generation = await kit.recallGenerations[handle] ?? 0

        await #expect(throws: GeniusLocusKitError.estateQuiesced(estateUUID: handle.estateUUID)) {
            try await read(kit, handle)
        }
        let after = await kit.recallGenerations[handle] ?? 0
        #expect(after == generation)
    }

    private func checkMounted(
        _ read: (GeniusLocusKit, EstateHandle) async throws -> Void
    ) async throws {
        let (kit, handle, _, _) = try await makeKit(owner: "mounted-maintenance-reads")
        let generation = await kit.recallGenerations[handle] ?? 0

        try await read(kit, handle)
        let after = await kit.recallGenerations[handle] ?? 0
        #expect(after == generation)
    }

    @Test func quiescedAllDrawers() async throws {
        try await checkQuiesced { kit, handle in
            _ = try await kit.allDrawers(in: handle, limit: 10)
        }
    }

    @Test func drainingAllDrawers() async throws {
        try await checkQuiesced(draining: true) { kit, handle in
            _ = try await kit.allDrawers(in: handle, limit: 10)
        }
    }

    @Test func mountedAllDrawers() async throws {
        try await checkMounted { kit, handle in
            _ = try await kit.allDrawers(in: handle, limit: 10)
        }
    }

    @Test func quiescedRecallLearnedReferences() async throws {
        try await checkQuiesced { kit, handle in
            _ = try await kit.recallLearnedReferences(handle)
        }
    }

    @Test func drainingRecallLearnedReferences() async throws {
        try await checkQuiesced(draining: true) { kit, handle in
            _ = try await kit.recallLearnedReferences(handle)
        }
    }

    @Test func mountedRecallLearnedReferences() async throws {
        try await checkMounted { kit, handle in
            _ = try await kit.recallLearnedReferences(handle)
        }
    }

    @Test func quiescedQidPendingDrawers() async throws {
        try await checkQuiesced { kit, handle in
            _ = try await kit.qidPendingDrawers(in: handle, limit: 10)
        }
    }

    @Test func drainingQidPendingDrawers() async throws {
        try await checkQuiesced(draining: true) { kit, handle in
            _ = try await kit.qidPendingDrawers(in: handle, limit: 10)
        }
    }

    @Test func mountedQidPendingDrawers() async throws {
        try await checkMounted { kit, handle in
            _ = try await kit.qidPendingDrawers(in: handle, limit: 10)
        }
    }

    @Test func quiescedCurrentAuditLog() async throws {
        try await checkQuiesced { kit, handle in
            _ = try await kit.currentAuditLog(in: handle)
        }
    }

    @Test func drainingCurrentAuditLog() async throws {
        try await checkQuiesced(draining: true) { kit, handle in
            _ = try await kit.currentAuditLog(in: handle)
        }
    }

    @Test func mountedCurrentAuditLog() async throws {
        try await checkMounted { kit, handle in
            _ = try await kit.currentAuditLog(in: handle)
        }
    }
}
