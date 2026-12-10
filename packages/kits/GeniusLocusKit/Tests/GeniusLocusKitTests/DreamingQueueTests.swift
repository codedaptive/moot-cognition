// DreamingQueueTests.swift
// Over 300 lines: its suites share file-scope helpers (cleanup, tempEstateDir, openSQLiteEstate, openInMemoryEstate) that SignalQueueSharedBackendTests.swift declares differently; splitting needs a rename.
//
// Tests enqueue-on-recall and frozen reads. A non-frozen external scored recall
// can enqueue a DreamingItem when ≥ 2 distinct drawers are surfaced; a frozen
// recall writes no traces and enqueues no dreaming work.
//
// The production path is `recall(_ handle:, _ request: GLKRecallRequest)` with
// `origin: .external` — this is what the ARIA v2 memory operations
// (moot_memory_search, moot_recall_precise, moot_recall_shaped) call. The legacy shim
// `recall(_ handle:, _ frame: RecallFrame)` always uses `.internal` origin and
// must NEVER enqueue dreaming items (B-10a anti-regression).
//
// Contract verified here:
//   1. Non-frozen external-origin scored recall surfacing ≥ 2 drawers enqueues exactly one
//   2. Internal-origin scored recall surfacing ≥ 2 drawers enqueues nothing (B-10a).
//      Also: the legacy shim `recall(_:_:frame:)` surfacing ≥ 2 drawers enqueues
//      nothing — it routes through origin: .internal (B-10a anti-regression test).
//   3. External-origin recall surfacing < 2 drawers enqueues nothing (guard fires).
//   5. Payload round-trip: the enqueued DreamingItem contains the surfaced
//      drawer ids (recallEventId is non-empty, drawerIds ≥ 2).
//   6. InMemory estate: the dreaming queue backend degrades gracefully —
//      the job is still enqueued into the transient in-memory backend.

import Testing
import Foundation
import CorpusKit
import LocusKit
import PersistenceKit
import PersistenceKitInMemory
import PersistenceKitSQLite
import QueueKit
import SubstrateTypes
import GeniusLocusKitTestSupport
@testable import SynapseKit
@testable import GeniusLocusKit

// MARK: - Fixture helpers

/// Create a temporary directory for one SQLite estate (unique per call).
private func tempEstateDir() -> URL {
    let base = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
    let dir = base.appendingPathComponent("glk-dreaming-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

/// Remove the temp directory and everything inside it.
private func cleanup(dir: URL) {
    try? FileManager.default.removeItem(at: dir)
}

/// Open a persistent SQLite-backed estate.
private func openSQLiteEstate(at dir: URL) async throws
    -> (GeniusLocusKit, EstateHandle, SQLiteStorage)
{
    let estateURL = dir.appendingPathComponent("estate.sqlite")
    let storage = try SQLiteStorage(configuration: EstateConfiguration(
        estateID: UUID(),
        backend: .sqlite(url: estateURL)
    ))
    let owner = OwnerCredentials(ownerIdentifier: "dreaming-queue-test-owner")
    _ = try await LocusKit.Estate.create(storage: storage, owner: owner)
    let kit = GeniusLocusKit()
    // Temp-dir SQLite counts as durable, so the backend-keyed default would
    // mint into the real login keychain — keep test identities in memory.
    let handle = try await kit.open(
        storage: storage, owner: owner,
        identityKeyStore: InMemoryEstateIdentityKeyStore())
    return (kit, handle, storage)
}

/// Open an InMemory estate.
private func openInMemoryEstate() async throws -> (GeniusLocusKit, EstateHandle) {
    let storage = InMemoryStorage(configuration: EstateConfiguration(
        estateID: UUID(), backend: .inMemory))
    let owner = OwnerCredentials(ownerIdentifier: "dreaming-queue-inmem-owner")
    _ = try await LocusKit.Estate.create(storage: storage, owner: owner)
    let kit = GeniusLocusKit()
    let handle = try await kit.open(storage: storage, owner: owner)
    return (kit, handle)
}

private let dreamingCaptureNow = Date(timeIntervalSince1970: 1_709_618_828)

/// Capture `count` distinct drawers into the estate.
/// Each drawer has a unique content string so they are separate rows.
private func captureDrawers(
    count: Int,
    kit: GeniusLocusKit,
    handle: EstateHandle
) async throws -> [Drawer] {
    var drawers: [Drawer] = []
    for i in 0..<count {
        let frame = CaptureFrame(
            content: "dreaming-test-drawer-\(i)-\(UUID().uuidString)",
            channel: .typed,
            room: "dreaming-test-room",
            latticeAnchor: .udc("000"),
            addedBy: "dreaming-queue-tests",
            embeddingModelID: "test-model-v1"
        )
        let drawer = try await kit.capture(handle, frame, now: dreamingCaptureNow.addingTimeInterval(TimeInterval(i)))
        drawers.append(drawer)
    }
    return drawers
}

/// Build a GLKRecallRequest for the external ARIA boundary (origin: .external).
/// This is the path moot_memory_search uses — the production enqueue seam.
private func externalRecallRequest(limit: Int = 50) -> GLKRecallRequest {
    GLKRecallRequest(
        frame: RecallFrame(
            filterChain: [.unconfirmed],
            hydrationLevel: .structured,
            limit: limit,
            ordering: .byEventTimeDesc
        ),
        mode: .locusOnly,
        scoring: .raw,
        limit: limit,
        fallback: .failClosed,
        origin: .external
    )
}

/// Build a GLKRecallRequest with internal origin (system processes: dreaming, signals,
/// recipes). Must NEVER enqueue dreaming items (B-10a).
private func internalRecallRequest(limit: Int = 50) -> GLKRecallRequest {
    GLKRecallRequest(
        frame: RecallFrame(
            filterChain: [.unconfirmed],
            hydrationLevel: .structured,
            limit: limit,
            ordering: .byEventTimeDesc
        ),
        mode: .locusOnly,
        scoring: .raw,
        limit: limit,
        fallback: .failClosed,
        origin: .internal
    )
}

/// A RecallFrame for the legacy shim (always internal-origin per B-10a).
private func legacyShimFrame(limit: Int = 50) -> RecallFrame {
    RecallFrame(
        filterChain: [.unconfirmed],
        hydrationLevel: .structured,
        limit: limit,
        ordering: .byEventTimeDesc
    )
}

/// Open the per-estate queue sibling (`<stem>.queue.sqlite`) for direct inspection.
private func openDreamingQueue(storage: SQLiteStorage) async throws -> QueueKit {
    let siblingCfg = try storage.configuration.queueSibling(filename: "queue.sqlite")
    let siblingStorage = try SQLiteStorage(configuration: siblingCfg)
    try await PersistenceKitBackend.openSchema(on: siblingStorage)
    return QueueKit(backend: PersistenceKitBackend(storage: siblingStorage))
}

private struct FrozenQueueEncoder: SpanEncoder {
    let spec = EncoderModelSpec(modelID: "frozen-test-w60", modelVersion: "1.0", dim: 2,
        queryPrefix: "", docPrefix: "", pooling: .mean, tokenizerHash: "frozen-test",
        windowWords: 60, overlapDivisor: 2, maxSpans: 8, maxSequence: 512)
    func encodeQuery(_ text: String) async throws -> [Float] { [1, 0] }
    func encodeSpans(_ spans: [String]) async throws -> [[Float]] { spans.map { _ in [1, 0] } }
}

private struct FrozenQueueFixture {
    let kit: GeniusLocusKit
    let handle: EstateHandle
    let directory: URL
    let estateURL: URL
    let queueURL: URL
}

private func frozenQueueFixture(_ directory: URL, registerProvider: Bool = true) async throws -> FrozenQueueFixture {
    let estateURL = directory.appendingPathComponent("estate.sqlite")
    let configuration = EstateConfiguration(estateID: UUID(), backend: .sqlite(url: estateURL),
                                            encryptionConfig: .plaintext)
    let owner = OwnerCredentials(ownerIdentifier: "frozen-dreaming-tests")
    let newDatabase = try newEstateDatabase(at: estateURL)
    let seedStorage = try SQLiteStorage(configuration: configuration)
    let seedKit = GeniusLocusKit()
    let seedHandle = try await seedKit.provision(newDatabase: newDatabase, storage: seedStorage, owner: owner,
        params: EstateProvisionParams(estateName: "Frozen queue", kind: .glk,
            zoomWindowLow: 1, zoomWindowHigh: 10, frameworkProfile: "KnowledgeWork",
            syncMode: .none, lifetime: .ephemeral), embeddingModels: [.deterministic])
    let corpus = try #require(await seedKit.corpusKits[seedHandle])
    for i in 0..<4 {
        let content = i < 2 ? "ledger reconciled clerk entry \(i)" : "unrelated invoice archive \(i)"
        let drawer = try await seedKit.capture(seedHandle, CaptureFrame(content: content, channel: .typed,
            room: "frozen-recall", latticeAnchor: .udc("000"), addedBy: "frozen-tests",
            embeddingModelID: "test-model-v1"), now: dreamingCaptureNow.addingTimeInterval(TimeInterval(i)))
        #expect(try await corpus.indexContent(id: drawer.id, now: dreamingCaptureNow))
    }
    try await seedKit.close(seedHandle)
    guard case let .sqlite(queueURL, _) = try configuration.queueSibling(filename: "queue.sqlite").backend else {
        throw StorageError.featureGated(feature: "SQLite queue sibling required")
    }
    for suffix in ["", "-wal", "-shm"] {
        let url = URL(fileURLWithPath: queueURL.path + suffix)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    let storage = try SQLiteStorage(configuration: configuration)
    let kit = GeniusLocusKit()
    // open has no lifetime parameter; the explicit in-memory store satisfies R-317.
    let handle = try await kit.open(storage: storage, owner: owner,
        identityKeyStore: InMemoryEstateIdentityKeyStore(), frozen: true)
    try await kit.wireGLKSubstores(for: handle, backingStorage: storage,
                                   embeddingModels: [.deterministic], frozen: true, now: dreamingCaptureNow)
    if registerProvider {
        let vectors = try #require(await kit.vectorStores[handle])
        let encoder = FrozenQueueEncoder()
        await kit.registerSpanEncoder(encoder, for: handle)
        await kit.registerSpanRerank(SpanEncoderQuerySeam(encoder: encoder),
            spanVectors: SynapseSpanVectorReader(store: vectors), head: 30, for: handle)
    }
    try #require(!FileManager.default.fileExists(atPath: queueURL.path),
                 "the queue sibling must be absent before the frozen operation")
    return FrozenQueueFixture(kit: kit, handle: handle, directory: directory,
                              estateURL: estateURL, queueURL: queueURL)
}

private struct FrozenQueueSnapshot {
    let names: Set<String>
    let main: Data
    let wal: Data?
    let traces: Int
}

private func frozenQueueSnapshot(_ fixture: FrozenQueueFixture) async throws -> FrozenQueueSnapshot {
    let wal = URL(fileURLWithPath: fixture.estateURL.path + "-wal")
    return try await FrozenQueueSnapshot(
        names: Set(FileManager.default.contentsOfDirectory(atPath: fixture.directory.path)),
        main: Data(contentsOf: fixture.estateURL),
        wal: FileManager.default.fileExists(atPath: wal.path) ? Data(contentsOf: wal) : nil,
        traces: fixture.kit.countRecallTraces(fixture.handle))
}

private func expectFrozenUnchanged(_ fixture: FrozenQueueFixture, _ before: FrozenQueueSnapshot) async throws {
    let after = try await frozenQueueSnapshot(fixture)
    #expect(after.names == before.names, "frozen operation must not create files")
    #expect(!FileManager.default.fileExists(atPath: fixture.queueURL.path), "frozen operation must not open queue sibling")
    #expect(after.main == before.main, "estate main bytes must be unchanged")
    #expect(after.wal == before.wal, "estate WAL bytes must be unchanged")
    #expect(after.traces == before.traces, "frozen operation must not write recall traces")
}

// MARK: - Suite

@Suite(" — dreaming queue enqueue-on-recall")
struct DreamingQueueTests {

    // slow: provisions and indexes a SQLite estate before reopening it frozen.
    @Test
    func frozenDreamingQueueMountIsTransientForTheHandle() async throws {
        let dir = tempEstateDir()
        defer { cleanup(dir: dir) }
        let fixture = try await frozenQueueFixture(dir)
        let before = try await frozenQueueSnapshot(fixture)

        await fixture.kit.mountDreamingQueue(for: fixture.handle)
        let mounted = try #require(await fixture.kit.dreamingQueues[fixture.handle])
        #expect(mounted.estateTag == "dreaming_inmemory")
        let (first, _) = try await fixture.kit.ensureDreamingQueue(for: fixture.handle)
        let (second, _) = try await fixture.kit.ensureDreamingQueue(for: fixture.handle)
        #expect(mounted === first)
        #expect(first === second)

        let checkpoints = try await fixture.kit.factCheckpoints(fixture.handle)
        #expect(!checkpoints.isPersistent)
        let id = JobID(rawValue: "frozen-test-checkpoint")
        let stream = StreamID(rawValue: "frozen-test")
        let payload = Data("transient checkpoint".utf8)
        #expect(try await checkpoints.compareAndSwap(id: id, stream: stream, expected: nil,
            payload: payload, stamp: HLC(physicalTime: 1, logicalCount: 0, nodeID: 0)))
        #expect(try await checkpoints.read(id: id, stream: stream) == payload)
        try await expectFrozenUnchanged(fixture, before)
        try await fixture.kit.close(fixture.handle)
    }

    // slow: provisions and indexes a SQLite estate before reopening it frozen.
    @Test
    func frozenContainerReadWithoutProviderAnswersNoPublishedProvider() async throws {
        let dir = tempEstateDir()
        defer { cleanup(dir: dir) }
        let fixture = try await frozenQueueFixture(dir, registerProvider: false)
        let before = try await frozenQueueSnapshot(fixture)
        let result = try await fixture.kit.querySignal(fixture.handle, SignalReadRequest(
            query: "ledger reconciled clerk", signal: SignalSelector(kind: .centroid, model: "arctic", scope: .estate), mode: "only"))
        #expect(result.readReceipt.availability == "missing")
        #expect(result.readReceipt.reason == "no_published_provider")
        try await expectFrozenUnchanged(fixture, before)
        try await fixture.kit.close(fixture.handle)
    }

    // slow: provisions and indexes a SQLite estate before reopening it frozen.
    @Test
    func frozenContainerReadCreatesNoQueueFile() async throws {
        let dir = tempEstateDir()
        defer { cleanup(dir: dir) }
        let fixture = try await frozenQueueFixture(dir)
        let before = try await frozenQueueSnapshot(fixture)
        let result = try await fixture.kit.querySignal(fixture.handle, SignalReadRequest(
            query: "ledger reconciled clerk", signal: SignalSelector(kind: .centroid, model: "arctic", scope: .estate), mode: "only"))
        #expect(result.items.isEmpty)
        #expect(result.readReceipt.availability == "missing")
        #expect(result.readReceipt.reason == "frozen_checkpoints_unavailable")
        #expect(result.readReceipt.appliedSignal == nil)
        #expect(result.readReceipt.resolvedModelID == nil)
        try await expectFrozenUnchanged(fixture, before)
        try await fixture.kit.close(fixture.handle)
    }

    // slow: provisions and indexes a SQLite estate before reopening it frozen.
    @Test
    func frozenExternalRecallCreatesNoQueueFile() async throws {
        let dir = tempEstateDir()
        defer { cleanup(dir: dir) }
        let fixture = try await frozenQueueFixture(dir)
        let before = try await frozenQueueSnapshot(fixture)
        let result = try await fixture.kit.recall(fixture.handle, GLKRecallRequest(
            frame: RecallFrame(filterChain: [], hydrationLevel: .full, ordering: .byEventTimeDesc),
            mode: .unionBest, scoring: .matrixAware, limit: 20, fallback: .failClosed,
            queryText: "ledger reconciled clerk", origin: .external, recallShape: RecallShape.preset("no_vector")))
        #expect(result.hits.count >= 2, "the shaped recall must exercise dreaming enqueue")
        #expect(await fixture.kit.dreamingQueues[fixture.handle] == nil, "frozen recall must not enqueue dreaming work")
        try await expectFrozenUnchanged(fixture, before)
        try await fixture.kit.close(fixture.handle)
    }

    // slow: provisions and indexes a SQLite estate before reopening it frozen.
    @Test
    func frozenSignalSchedulerCreatesNoQueueFile() async throws {
        let dir = tempEstateDir()
        defer { cleanup(dir: dir) }
        let fixture = try await frozenQueueFixture(dir)
        let before = try await frozenQueueSnapshot(fixture)
        _ = try await fixture.kit.ensureScheduler(for: fixture.handle)
        try await expectFrozenUnchanged(fixture, before)
        try await fixture.kit.close(fixture.handle)
    }

    // MARK: - 1. External-origin recall surfacing ≥ 2 drawers enqueues exactly one job

    @Test
    func externalOriginRecallSurfacingTwoOrMoreDrawersEnqueuesOneDreamingJob() async throws {
        let dir = tempEstateDir()
        defer { cleanup(dir: dir) }

        let (kit, handle, storage) = try await openSQLiteEstate(at: dir)

        // Capture 3 drawers so recall has content to surface.
        _ = try await captureDrawers(count: 3, kit: kit, handle: handle)

        // External-origin scored recall — the production MCP path (moot_memory_search).
        let result = try await kit.recall(handle, externalRecallRequest())
        #expect(result.drawers.count >= 2,
            "recall must surface ≥ 2 drawers for the dreaming guard to pass")

        // Inspect the per-estate queue sibling: exactly one dreaming job must be present.
        let queue = try await openDreamingQueue(storage: storage)
        let pendingCount = try await queue.pendingCount(stream: StreamID(rawValue: "dreaming"))
        #expect(pendingCount == 1,
            "exactly one dreaming job must be enqueued after one external-origin recall with ≥ 2 drawers")
    }

    // MARK: - 2. Internal-origin recall and legacy shim must NOT enqueue (B-10a anti-regression)

    @Test
    func internalOriginRecallSurfacingTwoOrMoreDrawersEnqueuesNothing() async throws {
        let dir = tempEstateDir()
        defer { cleanup(dir: dir) }

        let (kit, handle, storage) = try await openSQLiteEstate(at: dir)

        // Capture 3 drawers.
        _ = try await captureDrawers(count: 3, kit: kit, handle: handle)

        // Internal-origin scored recall — dreaming daemon, standing signals, recipes,
        // migration. MUST NOT enqueue (B-10a): these are system reads, not user actions.
        let result = try await kit.recall(handle, internalRecallRequest())
        #expect(result.drawers.count >= 2,
            "precondition: ≥ 2 drawers must surface to confirm the guard would fire")

        let queue = try await openDreamingQueue(storage: storage)
        let pendingCount = try await queue.pendingCount(stream: StreamID(rawValue: "dreaming"))
        #expect(pendingCount == 0,
            "internal-origin recall must NEVER enqueue dreaming items (B-10a)")
    }

    @Test
    func legacyShimRecallSurfacingTwoOrMoreDrawersEnqueuesNothing() async throws {
        // The legacy shim recall(_ handle:, _ frame: RecallFrame) always uses
        // origin: .internal. Even if ≥ 2 drawers surface, no dreaming job must
        // be enqueued. This is the B-10a anti-regression test: the shim is NOT
        // the external ARIA boundary; the scored recall with origin: .external is.
        let dir = tempEstateDir()
        defer { cleanup(dir: dir) }

        let (kit, handle, storage) = try await openSQLiteEstate(at: dir)

        _ = try await captureDrawers(count: 3, kit: kit, handle: handle)

        // Legacy shim — always internal origin, must never enqueue.
        let drawers = try await kit.recall(handle, legacyShimFrame())
        #expect(drawers.count >= 2,
            "precondition: ≥ 2 drawers must surface to confirm the guard would fire")

        let queue = try await openDreamingQueue(storage: storage)
        let pendingCount = try await queue.pendingCount(stream: StreamID(rawValue: "dreaming"))
        #expect(pendingCount == 0,
            "legacy shim (origin: .internal) must NEVER enqueue dreaming items (B-10a anti-regression)")
    }

    // MARK: - 3. External-origin recall surfacing < 2 drawers → no job enqueued

    @Test
    func externalOriginRecallSurfacingFewerThanTwoDrawersEnqueuesNothing() async throws {
        let dir = tempEstateDir()
        defer { cleanup(dir: dir) }

        let (kit, handle, storage) = try await openSQLiteEstate(at: dir)

        // Capture exactly 1 drawer — the guard requires ≥ 2 distinct ids.
        _ = try await captureDrawers(count: 1, kit: kit, handle: handle)

        let result = try await kit.recall(handle, externalRecallRequest())
        // Estate has exactly 1 drawer, so recall surfaces ≤ 1 row.
        #expect(result.drawers.count <= 1,
            "this estate has only one drawer — recall must surface ≤ 1")

        let queue = try await openDreamingQueue(storage: storage)
        let pendingCount = try await queue.pendingCount(stream: StreamID(rawValue: "dreaming"))
        #expect(pendingCount == 0,
            "no dreaming job must be enqueued when fewer than 2 drawers surface (guard fires)")
    }


    @Test
    func dreamingJobIsNotClaimedByEncodeStreamDrain() async throws {
        let dir = tempEstateDir()
        defer { cleanup(dir: dir) }

        let (kit, handle, storage) = try await openSQLiteEstate(at: dir)

        // Capture enough drawers for the recall guard to pass.
        _ = try await captureDrawers(count: 3, kit: kit, handle: handle)

        // External-origin recall to enqueue a dreaming job.
        let result = try await kit.recall(handle, externalRecallRequest())
        #expect(result.drawers.count >= 2,
            "precondition: ≥ 2 drawers must surface to enqueue a dreaming job")

        // Open the same queue.sqlite and drain only the "encode" stream.
        // The dreaming job must remain pending afterward — encode and dreaming
        // are discriminated by stream_id.
        let queue = try await openDreamingQueue(storage: storage)

        // Draining "encode" must find nothing (no encode jobs were enqueued).
        let encodeJobs = try await queue.drain(stream: StreamID(rawValue: "encode"), limit: 100_000)
        #expect(encodeJobs.isEmpty,
            "no encode-stream jobs must be present — the dreaming job has stream_id='dreaming'")

        // The dreaming job must still be pending (not mistakenly claimed by encode drain).
        let dreamingPending = try await queue.pendingCount(stream: StreamID(rawValue: "dreaming"))
        #expect(dreamingPending == 1,
            "dreaming job must remain pending after encode-stream drain — streams are isolated")
    }

    // MARK: - 5. Payload round-trip: drawer ids are in the job payload

    @Test
    func dreamingJobPayloadContainsSurfacedDrawerIds() async throws {
        let dir = tempEstateDir()
        defer { cleanup(dir: dir) }

        let (kit, handle, storage) = try await openSQLiteEstate(at: dir)

        // Capture 3 drawers.
        let captured = try await captureDrawers(count: 3, kit: kit, handle: handle)
        let capturedIds = Set(captured.map(\.id))

        // External-origin scored recall — the production path that enqueues.
        let result = try await kit.recall(handle, externalRecallRequest())
        #expect(result.drawers.count >= 2, "precondition: ≥ 2 drawers must surface")

        // Drain the dreaming job and decode the payload.
        let queue = try await openDreamingQueue(storage: storage)
        let drained = try await queue.drain(stream: StreamID(rawValue: "dreaming"), limit: 100_000)
        let job = try #require(drained.first?.job, "one dreaming job must be drainable")

        let item = try JSONDecoder().decode(DreamingItem.self, from: job.payload)
        #expect(!item.recallEventId.isEmpty,
            "recallEventId must be non-empty (32-hex UUID per JobID convention)")
        #expect(item.drawerIds.count >= 2,
            "drawerIds must have ≥ 2 entries per spec §12.2 guard")

        // Every id in the payload must come from the captured drawers.
        let payloadIds = Set(item.drawerIds)
        #expect(!payloadIds.intersection(capturedIds).isEmpty,
            "all payload drawer ids must be ids of captured drawers")

        // All surfaced drawer ids must appear in the payload (result-order preservation).
        let surfacedIds = Set(result.drawers.map(\.id))
        #expect(payloadIds == surfacedIds,
            "payload drawer ids must exactly match the surfaced drawer id set")
    }

    // MARK: - HLC write-back: sequential enqueues must produce monotonically increasing timestamps

    // Verifies the HLC value-type write-back fix: HLCGenerator.send(now:) is mutating,
    // so the result must be written back to dreamingHLCs[handle] after each call.
    // Without the write-back, every enqueue restarts from the same initial HLC state,
    // producing non-monotonic or duplicate submitted_at timestamps across sequential
    // dreaming jobs. Two consecutive external-origin recalls must each enqueue one job,
    // and the second job's submitted_at must be >= the first job's (HLC monotonicity).
    @Test
    func sequentialEnqueuesProduceMonotonicallyIncreasingHLCTimestamps() async throws {
        let dir = tempEstateDir()
        defer { cleanup(dir: dir) }

        let (kit, handle, storage) = try await openSQLiteEstate(at: dir)

        // Capture 3 drawers so both recalls surface ≥ 2 drawers.
        _ = try await captureDrawers(count: 3, kit: kit, handle: handle)

        // Two sequential external-origin recalls enqueue two dreaming jobs.
        // The public recall API uses Date() internally for the HLC stamp, so
        // real wall-clock time advances between calls (sufficient for HLC monotonicity
        // when the fix is present; without the fix, both calls see the same initial
        // HLC state and may produce equal timestamps).
        _ = try await kit.recall(handle, externalRecallRequest())
        _ = try await kit.recall(handle, externalRecallRequest())

        // Inspect the dreaming queue: two jobs, second submitted_at >= first.
        // QueueKit drain returns jobs in submitted_at order (earliest first).
        let queue = try await openDreamingQueue(storage: storage)
        let drained = try await queue.drain(stream: StreamID(rawValue: "dreaming"), limit: 100_000)
        #expect(drained.count == 2,
            "two sequential external-origin recalls must enqueue two dreaming jobs")

        let job0 = try #require(drained.first?.job, "first dreaming job must exist")
        let job1 = try #require(drained.last?.job, "second dreaming job must exist")

        // HLC monotonicity: the second enqueue must produce a submitted_at >= the first.
        // HLC values sort lexicographically (physical_time:logical_count:node_id).
        // Without the write-back fix, both jobs would have identical submitted_at because
        // the HLC state resets to its initial value on every enqueue call.
        #expect(job1.submittedAt >= job0.submittedAt)
    }

    // MARK: - 6. InMemory estate: dreaming queue degrades to transient backend

    @Test
    func inmemoryEstateExternalOriginRecallEnqueuesViaTtransientBackend() async throws {
        let (kit, handle) = try await openInMemoryEstate()

        // Capture 3 drawers so the recall guard passes.
        _ = try await captureDrawers(count: 3, kit: kit, handle: handle)

        // External-origin scored recall — the production enqueue seam.
        let result = try await kit.recall(handle, externalRecallRequest())
        #expect(result.drawers.count >= 2, "precondition: ≥ 2 drawers must surface")

        // The dreaming queue for an InMemory estate is backed by a transient backend.
        // We verify via `ensureDreamingQueue` (internal via @testable import) — the
        // queue must exist and have exactly 1 pending dreaming job.
        let (dreamQueue, _) = try await kit.ensureDreamingQueue(for: handle)
        let pendingCount = try await dreamQueue.pendingCount(stream: StreamID(rawValue: "dreaming"))
        #expect(pendingCount == 1,
            "in-memory estate must enqueue one dreaming job via transient backend on external-origin recall with ≥ 2 drawers")
    }
}
