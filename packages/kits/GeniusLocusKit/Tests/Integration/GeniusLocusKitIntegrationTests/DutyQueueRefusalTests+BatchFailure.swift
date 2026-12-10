import Foundation
import GeniusLocusKitTestSupport
import LatticeLib
import LocusKit
import PersistenceKit
import QueueKit
import SubstrateTypes
import Testing
@testable import GeniusLocusKit

// Duty queue refusals: drain batch failures wrapped or passed through, and a committed batch kept
// when the done reply fails.

@Test
func drainDutyWrapsFactsBackfillBatchFailure() async throws {
    let (kit, handle) = try await openEstate(owner: "duty-facts-batch-failure")
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    try #require(try await kit.enqueueDuty(.factsBackfill, in: handle, now: now))
    try await dropDutyFixtureTable("drawers", kit: kit, handle: handle)

    await #expect(throws: GeniusLocusKitError.underlyingEstateFailure(
        reason: "duty facts-backfill: invalidQuery(detail: \"query: table drawers not found\")")) {
        try await kit.drainDuty(.factsBackfill, in: handle, now: now)
    }
    try await kit.close(handle)
}

@Test
func drainDutyPaysBatchWhenDoneReplyFails() async throws {
    struct QueueDroppingProducer: SubjectProducer {
        let pipelineVersion = "duty-test"
        let dropQueue: @Sendable () async throws -> Void
        func subject(forContent content: String) async throws -> String {
            try await dropQueue()
            return "Test subject"
        }
    }

    let (kit, handle) = try await openEstate(owner: "duty-done-reply-failure")
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let estate = try await kit.estate(for: handle)
    _ = try await estate.captureBatch([
        CaptureFrame(content: "Duty reply fixture", channel: .typed, room: "duty-failure",
            latticeAnchor: LatticeAnchor(udcCode: "000"), addedBy: "test", embeddingModelID: "test-v1")
    ], now: now.addingTimeInterval(-10))
    try await kit.registerSubjectProducer(QueueDroppingProducer {
        try await dropDutyQueueTable(kit: kit, handle: handle)
    }, for: handle)
    try #require(try await kit.enqueueDuty(.subjectBackfill, in: handle, now: now))

    do {
        let report = try await kit.drainDuty(.subjectBackfill, in: handle, now: now)
        #expect(report.jobsRun == 1)
        #expect(report.unitsPaid == 1)
        #expect(report.remainingDebt == 0)
    } catch {
        Issue.record("committed duty batch must not throw on done reply failure: \(error)")
    }
    try await kit.close(handle)
}

@Test(arguments: [
    (kind: DutyKind.subjectBackfill, table: "drawers", count: 1),
    (kind: DutyKind.anomalySweep, table: "drawers", count: 1),
    (kind: DutyKind.chestRebin, table: "container_fingerprints", count: 500)
])
func drainDutyPassesThroughBatchFailure(_ row: (kind: DutyKind, table: String, count: Int)) async throws {
    let (kit, handle) = try await openEstate(owner: "duty-passthrough-\(row.kind.rawValue)")
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let estate = try await kit.estate(for: handle)
    _ = try await estate.captureBatch((0..<row.count).map { index in
        CaptureFrame(content: "Duty failure fixture \(index)", channel: .typed, room: "duty-failure",
            latticeAnchor: LatticeAnchor(udcCode: "000"), addedBy: "test", embeddingModelID: "test-v1")
    }, now: now.addingTimeInterval(-10))
    if row.kind == .subjectBackfill {
        try await kit.registerSubjectProducer(DutySubjectProducer(), for: handle)
    }
    try #require(try await kit.enqueueDuty(row.kind, in: handle, now: now))
    try await dropDutyFixtureTable(row.table, kit: kit, handle: handle)

    await #expect(throws: StorageError.invalidQuery(detail: "query: table \(row.table) not found")) {
        try await kit.drainDuty(row.kind, in: handle, now: now)
    }
    try await kit.close(handle)
}
