import Foundation
import GeniusLocusKitTestSupport
import LatticeLib
import LocusKit
import PersistenceKit
import QueueKit
import SubstrateTypes
import Testing
@testable import GeniusLocusKit

// Shared setup for the DutyQueueRefusalTests files: the queue-table and fixture-table drops, the
// stub subject producer and the always-cancelling lattice scorer the census test activates.

func dropDutyQueueTable(kit: GeniusLocusKit, handle: EstateHandle) async throws {
    let (queue, _) = try await kit.ensureDreamingQueue(for: handle)
    let backend = try #require(queue.backend as? PersistenceKitBackend)
    try await backend.storage.migrate(to: SchemaDeclaration(
        kitID: "duty-queue-failure-fixture", version: 1, tables: [],
        migrations: [Migration(fromVersion: 0, toVersion: 1, operations: [.dropTable(name: "queuekit_jobs")])]))
}

struct DutySubjectProducer: SubjectProducer {
    let pipelineVersion = "duty-test"
    func subject(forContent content: String) async throws -> String { "Test subject" }
}

func dropDutyFixtureTable(_ table: String, kit: GeniusLocusKit, handle: EstateHandle) async throws {
    let storage = try #require(await kit.storages[handle])
    try await storage.migrate(to: SchemaDeclaration(
        kitID: "duty-failure-fixture", version: 1, tables: [],
        migrations: [Migration(fromVersion: 0, toVersion: 1, operations: [.dropTable(name: table)])]))
}

struct DutyLatticeScorer: LatticeScorer {
    let packageID = "duty-test", providerRecipeID = "duty-test", policyProfileID = "test"
    let supportedLanguages: Set<String> = ["en"]
    let labelLimit = 1, inputLimit = 4_096
    func score(request: LatticeScoreRequest) async throws -> LatticeScoreResult {
        throw CancellationError()
    }
}
