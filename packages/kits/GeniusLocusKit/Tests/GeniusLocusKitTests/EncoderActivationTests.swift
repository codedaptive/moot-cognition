// EncoderActivationTests.swift
// Over 300 lines: its suites share file-scope helpers (scratchURL, sqliteStorageAt, glkParams) that EmbeddingProviderConsumptionTests.swift declares differently; splitting needs a rename.
//
// The `"encoder"` value of the `embedding_provider` manifest key and its
// failure contract: a device without the model directory (the default
// resolver) and a directory whose vocabulary hashes wrong both leave the
// estate with no encoder, log once, and never throw out of the open path;
// the Corpus ensemble stays the five-signal default. Plus the two companion
// manifest keys and their defaults.
//
// Failure modes: a factory error escaping `wireSubstores` (the provision
// would throw), the encoder being appended to the ensemble as if it were a
// provider, or a malformed `encoder_head` breaking the open instead of
// falling back to the default.
//
// The lane-off suite: an estate whose `encoder_models` registry holds no
// active row has its encoder lane OFF. The span-encode duty and the
// fact-vector pass retry activation without seeding, request no model,
// register no encoder and write no row under any model id (not the floor
// model, not the bundled one); the drawer and the fact stay owed and both
// drain lanes read `encoder off: no active encoder recorded`. Once the
// bundled row is seeded, the next retry requests exactly that model and the
// debt pays under it. Failure modes: a substitute model (the floor) encoding
// rows the estate never recorded, or a retry quietly reseeding the registry.
// The same suite pins the lane-off once-set (one entry per handle per open,
// cleared on close, never set for a handle whose storage is gone), a frozen
// open of an estate with no active row (nothing seeded, nothing requested),
// and an open handle whose registry read fails (`encoder off: active encoder
// record unreadable`).
//
// Storage: SQLite so the manifest key written in one lifecycle survives the
// close + re-provision that runs `wireSubstores` again (same pattern as
// EmbeddingProviderConsumptionTests). `lifetime: .ephemeral` keeps Ed25519
// identities out of the real Keychain.

import Testing
import Foundation
import LocusKit
import CorpusKit
import CorpusKitProviders
import SynapseKit
import PersistenceKit
import PersistenceKitInMemory
import PersistenceKitSQLite
import GeniusLocusKitTestSupport
@testable import GeniusLocusKit

private func scratchURL() -> URL {
    TestScratch.directory
        .appendingPathComponent("glk-encoder-act-\(UUID().uuidString).sqlite3")
}

private func sqliteStorageAt(_ url: URL) throws -> any Storage {
    try SQLiteStorage(configuration: EstateConfiguration(
        estateID: UUID(),
        backend: .sqlite(url: url, busyTimeout: 5.0)))
}

/// The wiring instant: a fixed value, so the reopen reads no clock.
private let reopenWiringInstant = Date(timeIntervalSince1970: 1_790_000_100)

/// Reopen a provisioned GLK estate the way serve does: `open`, then
/// `wireSubstores`, which applies the provisioned embedding provider.
/// Provisioning is creation only (S-234 R-3), so a reopen never goes through provision.
private func reopenAndWire(_ kit: GeniusLocusKit, url: URL, owner: OwnerCredentials) async throws -> EstateHandle {
    let storage = try sqliteStorageAt(url)
    let handle = try await kit.open(storage: storage, owner: owner,
                                    identityKeyStore: InMemoryEstateIdentityKeyStore())
    try await kit.wireSubstores(for: handle, kind: .glk, backingStorage: storage, now: reopenWiringInstant)
    return handle
}

private func glkParams(estateName: String) -> EstateProvisionParams {
    EstateProvisionParams(
        estateName: estateName,
        kind: .glk,
        zoomWindowLow: 1,
        zoomWindowHigh: 10,
        frameworkProfile: "KnowledgeWork",
        syncMode: .none,
        lifetime: .ephemeral)
}

/// Resolver that points every model id at one fixed directory.
private struct FixedDirectoryResolver: ModelDirectoryResolving {
    let directory: URL
    func encoderModelDirectory(for modelID: String) -> URL? { directory }
}

/// Resolver that records every model id requested and returns nil (no
/// model directory on this device). Used to prove activation read the
/// seeded row id rather than the floor model id.
private final class SpyResolver: ModelDirectoryResolving, @unchecked Sendable {
    private let lock = NSLock()
    private var _requested: [String] = []

    var requested: [String] {
        lock.lock(); defer { lock.unlock() }
        return _requested
    }

    func encoderModelDirectory(for modelID: String) -> URL? {
        lock.lock(); defer { lock.unlock() }
        _requested.append(modelID)
        return nil
    }
}

@Suite("Encoder activation — constants", .scratchDirectory)
struct EncoderActivationConstantTests {

    @Test("provider id and manifest keys are the wire strings")
    func wireStrings() {
        #expect(GeniusLocusKit.encoderProviderID == "encoder")
        #expect(GeniusLocusKit.encoderHeadMetaKey == "encoder_head")
        #expect(GeniusLocusKit.encoderBatchMetaKey == "encoder_batch")
        #expect(GeniusLocusKit.encoderHeadMetaKey != GeniusLocusKit.embeddingProviderMetaKey)
    }

    @Test("defaults are head 30 and batch 64 off iOS")
    func defaults() {
        #expect(GeniusLocusKit.defaultEncoderHead == 30)
#if os(iOS)
        #expect(GeniusLocusKit.defaultEncoderBatch == 16)
#else
        #expect(GeniusLocusKit.defaultEncoderBatch == 64)
#endif
    }
}

@Suite("Encoder activation — failure contract and manifest keys", .serialized, .scratchDirectory)
struct EncoderActivationEstateTests {
    private static let now = Date(timeIntervalSince1970: 1_790_000_000)

    @Test("provision writes the default encoder key; an estate that names a provider keeps it")
    func provisionDefaultEncoder() async throws {
        let kit = GeniusLocusKit()
        let url = scratchURL()
        let owner = OwnerCredentials(ownerIdentifier: "encoder-act-default")
        let params = glkParams(estateName: "EncoderDefaultEstate")

        // A fresh provision is born with the encoder as its recall stage.
        let handle = try await kit.provision(newDatabase: try newEstateDatabase(at: url), storage: try sqliteStorageAt(url), owner: owner, params: params)
        #expect(try await kit.provisionedEmbeddingProvider(for: handle) == GeniusLocusKit.encoderProviderID)
        // Idempotent: a second call writes nothing.
        #expect(try await kit.provisionDefaultEncoderIfAbsent(for: handle) == false)
        // An estate that names another provider is never overwritten.
        try await kit.provisionEmbeddingProvider("apple-nl-v1", for: handle)
        #expect(try await kit.provisionDefaultEncoderIfAbsent(for: handle) == false)
        #expect(try await kit.provisionedEmbeddingProvider(for: handle) == "apple-nl-v1")
        // A cleared key is absent again and the default returns.
        try await kit.provisionEmbeddingProvider("", for: handle)
        #expect(try await kit.provisionDefaultEncoderIfAbsent(for: handle) == true)
        #expect(try await kit.provisionedEmbeddingProvider(for: handle) == GeniusLocusKit.encoderProviderID)
        try await kit.close(handle)
    }

    @Test("encoder provisioned without a model directory: no encoder, ensemble untouched, no throw")
    func noModelDirectory() async throws {
        let kit = GeniusLocusKit()
        let url = scratchURL()
        let owner = OwnerCredentials(ownerIdentifier: "encoder-act-nodir")
        let params = glkParams(estateName: "EncoderNoDirEstate")

        let handle1 = try await kit.provision(newDatabase: try newEstateDatabase(at: url), storage: try sqliteStorageAt(url), owner: owner, params: params)
        try await kit.provisionEmbeddingProvider(GeniusLocusKit.encoderProviderID, for: handle1)
        try await kit.close(handle1)

        // The reopen (open, then wireSubstores, as serve does) runs
        // applyProvisionedEmbeddingProvider → activateSpanEncoder with the
        // default (nil) resolver.
        let handle2 = try await reopenAndWire(kit, url: url, owner: owner)
        #expect(await kit.registeredSpanEncoder(for: handle2) == nil)
        let corpus = try #require(await kit.corpusKits[handle2])
        let modelIDs = await corpus.providerGenerations().map(\.modelID)
        // The ensemble is the default dense ensemble exactly — Random Indexing
        // alone, since LSA is wing-scoped (ADR-032) — and the encoder is never
        // a member of it.
        #expect(modelIDs == ["random-indexing-v1"],
                "the encoder is never an ensemble member, got \(modelIDs)")
        try await kit.close(handle2)
    }

    @Test("encoder provisioned with a wrong-vocab directory: factory error stays inside the lifecycle")
    func hashMismatchDirectory() async throws {
        let dir = TestScratch.directory
            .appendingPathComponent("glk-encoder-act-model-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data("[PAD]\n[UNK]\n[CLS]\n[SEP]\nhello\n".utf8).write(to: dir.appendingPathComponent("vocab.txt"))

        let kit = GeniusLocusKit()
        await kit.setModelDirectoryResolver(FixedDirectoryResolver(directory: dir))
        let url = scratchURL()
        let owner = OwnerCredentials(ownerIdentifier: "encoder-act-hash")
        let params = glkParams(estateName: "EncoderHashEstate")

        let handle1 = try await kit.provision(newDatabase: try newEstateDatabase(at: url), storage: try sqliteStorageAt(url), owner: owner, params: params)
        try await kit.provisionEmbeddingProvider(GeniusLocusKit.encoderProviderID, for: handle1)
        try await kit.close(handle1)

        // The reopen wires the estate; the resolver returns the directory; the
        // factory throws tokenizerMismatch; the lifecycle swallows it (one log line).
        let handle2 = try await reopenAndWire(kit, url: url, owner: owner)
        #expect(await kit.registeredSpanEncoder(for: handle2) == nil)
        try await kit.close(handle2)
    }

    @Test("provision seeds the active encoder_models row and activation reads it")
    func provisionSeedsTheActiveEncoderRowAndActivatesUnderIt() async throws {
        // SpyResolver records which model ids activation requests; returns nil
        // so no model loads (tests the seeding path, not the encoder load path).
        let spy = SpyResolver()
        let kit = GeniusLocusKit()
        await kit.setModelDirectoryResolver(spy)
        let url = scratchURL()
        let owner = OwnerCredentials(ownerIdentifier: "encoder-act-seed")
        let newDatabase = try newEstateDatabase(at: url)
        let storage = try sqliteStorageAt(url)

        let handle = try await kit.provision(newDatabase: newDatabase, storage: storage, owner: owner,
                                             params: glkParams(estateName: "EncoderSeedEstate"))

        // The seam seeds the bundled row as the active entry at open.
        let registry = EncoderModelStore(storage: storage)
        let activeRow = try await registry.active()
        #expect(activeRow?.modelID == EncoderModelSeed.modelID)
        #expect(activeRow?.isActive == true)

        // Activation asked the resolver for the seeded row's id, not the
        // floor model (minilm-l6-v2-w60), proving it read the seeded row.
        // A build with the CrossEncoder trait asks for the cross model second:
        // its activation follows the span encoder's.
#if MOOTX01_CROSS_ENCODER
        #expect(spy.requested == [EncoderModelSeed.modelID, CrossEncoderProfile.minilmL6.modelID])
#else
        #expect(spy.requested == [EncoderModelSeed.modelID])
#endif

        // Spy returns nil: no model directory, so no encoder and no rerank stage.
        #expect(await kit.isSpanRerankRegistered(for: handle) == false)
        #expect(await kit.registeredSpanEncoder(for: handle) == nil)

        // Capture one drawer; assert the VectorStore has no span rows yet
        // (the span-encode standing signal has not run).
        let frame = CaptureFrame(content: "encoder seed test content", channel: .typed,
                                 room: "encoder-seed-tests", latticeAnchor: .udc("000"),
                                 addedBy: "encoder-seed-tests", embeddingModelID: "test-v1")
        let drawer = try await kit.capture(handle, frame, now: Self.now)
        let vectors = try #require(await kit.registeredVectorStore(for: handle))
        let spanRows = try await vectors.spanVectors(itemIDs: [drawer.id],
                                                     modelID: EncoderModelSeed.modelID)
        #expect(spanRows.isEmpty)

        // Seeding is idempotent: the active row already exists.
        let wasSeeded = try await kit.seedDefaultEncoderModelIfAbsent(for: handle)
        #expect(wasSeeded == false)
        #expect(try await registry.all().count == 1)

        try await kit.close(handle)
    }

    @Test("serve open path seeds the encoder row through wireGLKSubstores")
    func serveOpenPathSeedsThroughWireGLKSubstores() async throws {
        let url = scratchURL()
        let owner = OwnerCredentials(ownerIdentifier: "encoder-seed-serve")

        // LocusOnly provision so the encoder key is NOT written (the provision
        // path gates on params.kind != .locusOnly). This mimics the first-run
        // state of an estate provisioned before the encoder was configured.
        let kit1 = GeniusLocusKit()
        let locusParams = EstateProvisionParams(
            estateName: "EncoderServeSeedEstate",
            kind: .locusOnly,
            zoomWindowLow: 1, zoomWindowHigh: 10,
            frameworkProfile: "KnowledgeWork",
            syncMode: .none, lifetime: .ephemeral)
        let h1 = try await kit1.provision(newDatabase: try newEstateDatabase(at: url), storage: try sqliteStorageAt(url), owner: owner,
                                          params: locusParams)
        try await kit1.close(h1)

        // Serve open path: open + provisionDefaultEncoderIfAbsent + wireGLKSubstores.
        let kit2 = GeniusLocusKit()
        let storage2 = try sqliteStorageAt(url)
        let handle = try await kit2.open(storage: storage2, owner: owner,
                                         identityKeyStore: InMemoryEstateIdentityKeyStore())

        // Write the encoder key (ServeCommand does this on first run).
        let keyWritten = try await kit2.provisionDefaultEncoderIfAbsent(for: handle)
        #expect(keyWritten == true)

        // The registry is empty before wiring: no row has been seeded yet.
        let registry = EncoderModelStore(storage: storage2)
        #expect(try await registry.active() == nil)

        // Wire substores: activateSpanEncoderIfProvisioned runs and seeds the row.
        try await kit2.wireGLKSubstores(for: handle, backingStorage: storage2, now: Self.now)

        // After wiring the bundled row is present as the active entry.
        let activeRow = try await registry.active()
        #expect(activeRow?.modelID == EncoderModelSeed.modelID)

        try await kit2.close(handle)
    }

    /// Runs only where the Arctic model directory exists (`MOOT_ENCODER_MODEL_DIR`
    /// names it): the seeded row loads, the rerank stage registers on the fresh
    /// estate, and a captured drawer still has no span rows until the span-encode
    /// signal runs. Skipped elsewhere; the report records whether it ran.
    @Test("a real model directory registers the rerank stage on a fresh estate",
          .enabled(if: ProcessInfo.processInfo.environment["MOOT_ENCODER_MODEL_DIR"] != nil))
    func realModelRegistersTheRerankStage() async throws {
        let path = try #require(ProcessInfo.processInfo.environment["MOOT_ENCODER_MODEL_DIR"])
        let kit = GeniusLocusKit()
        await kit.setModelDirectoryResolver(FixedDirectoryResolver(directory: URL(fileURLWithPath: path, isDirectory: true)))
        let url = scratchURL()
        let newDatabase = try newEstateDatabase(at: url)
        let storage = try sqliteStorageAt(url)
        let owner = OwnerCredentials(ownerIdentifier: "encoder-act-real")
        let handle = try await kit.provision(newDatabase: newDatabase, storage: storage, owner: owner,
                                             params: glkParams(estateName: "EncoderRealModelEstate"))
        #expect(try await EncoderModelStore(storage: storage).active()?.modelID == EncoderModelSeed.modelID)
        #expect(await kit.isSpanRerankRegistered(for: handle) == true)
        let frame = CaptureFrame(content: "encoder real model test content", channel: .typed,
                                 room: "encoder-real-tests", latticeAnchor: .udc("000"),
                                 addedBy: "encoder-real-tests", embeddingModelID: "test-v1")
        let drawer = try await kit.capture(handle, frame, now: Self.now)
        let vectors = try #require(await kit.registeredVectorStore(for: handle))
        #expect(try await vectors.spanVectors(itemIDs: [drawer.id], modelID: EncoderModelSeed.modelID).isEmpty)
        try await kit.close(handle)
    }

    @Test("encoder_head / encoder_batch round-trip, malformed values fall back to defaults")
    func manifestKeys() async throws {
        let kit = GeniusLocusKit()
        let owner = OwnerCredentials(ownerIdentifier: "encoder-act-keys")
        let url = scratchURL()
        let handle = try await kit.provision(
            newDatabase: try newEstateDatabase(at: url), storage: try sqliteStorageAt(url), owner: owner,
            params: glkParams(estateName: "EncoderKeysEstate"))

        #expect(await kit.provisionedEncoderHead(for: handle) == GeniusLocusKit.defaultEncoderHead)
        #expect(await kit.provisionedEncoderBatch(for: handle) == GeniusLocusKit.defaultEncoderBatch)

        try await kit.provisionEncoderHead(45, for: handle)
        try await kit.provisionEncoderBatch(8, for: handle)
        #expect(await kit.provisionedEncoderHead(for: handle) == 45)
        #expect(await kit.provisionedEncoderBatch(for: handle) == 8)

        // A malformed or non-positive value never breaks a read: default.
        let estate = try await kit.estate(for: handle)
        try await estate.setMeta(key: GeniusLocusKit.encoderHeadMetaKey, value: "thirty")
        try await estate.setMeta(key: GeniusLocusKit.encoderBatchMetaKey, value: "0")
        #expect(await kit.provisionedEncoderHead(for: handle) == GeniusLocusKit.defaultEncoderHead)
        #expect(await kit.provisionedEncoderBatch(for: handle) == GeniusLocusKit.defaultEncoderBatch)
        try await kit.close(handle)
    }
}

/// Deterministic span encoder carrying the RECORDED model's spec (the
/// bundled `encoder_models` row), so the duty writes rows under the id the
/// registry names. Stands in for the real model load, which needs a model
/// directory on disk; `dim` matches the spec so the row store accepts it.
private struct RecordedRowStubEncoder: SpanEncoder {
    let spec = EncoderModelSpec(row: GeniusLocusKit.defaultEncoderModelRow(isActive: true))
    private func vector() -> [Float] {
        var v = [Float](repeating: 0, count: spec.dim)
        v[0] = 1
        return v
    }
    func encodeQuery(_ text: String) async throws -> [Float] { vector() }
    func encodeSpans(_ spans: [String]) async throws -> [[Float]] { spans.map { _ in vector() } }
}

/// A recorded-row encoder loaded on the GPU fallback that counts the duty's
/// engine re-attempts.
private final class FallbackPlacedEncoder: SpanEncoder, @unchecked Sendable {
    let spec = EncoderModelSpec(row: GeniusLocusKit.defaultEncoderModelRow(isActive: true))
    private let lock = NSLock()
    private var count = 0
    var reattempts: Int { lock.withLock { count } }
    private func vector() -> [Float] {
        var v = [Float](repeating: 0, count: spec.dim)
        v[0] = 1
        return v
    }
    func encodeQuery(_ text: String) async throws -> [Float] { vector() }
    func encodeSpans(_ spans: [String]) async throws -> [[Float]] { spans.map { _ in vector() } }
    func computePlacement() async -> ComputePlacement? {
        .fallback(.gpu, reason: "no ANE resources (transient; retry)")
    }
    func reattemptEngine() async { lock.withLock { count += 1 } }
}

@Suite("Encoder activation — the reported compute unit", .serialized, .scratchDirectory)
struct EncoderActivationPlacementTests {

    private static let now = Date(timeIntervalSince1970: 1_790_000_000)

    @Test("the span-encode and fact-vector lanes name the encoder's unit, and the duty re-attempts the engine")
    func placementInTheStatusAndTheDuty() async throws {
        let kit = GeniusLocusKit()
        await kit.setModelDirectoryResolver(SpyResolver())
        let url = scratchURL()
        let handle = try await kit.provision(newDatabase: try newEstateDatabase(at: url), storage: try sqliteStorageAt(url),
                                             owner: OwnerCredentials(ownerIdentifier: "encoder-placement"),
                                             params: glkParams(estateName: "EncoderPlacementEstate"))
        let encoder = FallbackPlacedEncoder()
        await kit.registerSpanEncoder(encoder, for: handle)
        _ = try await kit.capture(handle, CaptureFrame(
            content: "encoder placement drawer content", channel: .typed, room: "encoder-placement",
            latticeAnchor: .udc("000"), addedBy: "encoder-placement", embeddingModelID: "test-v1"), now: Self.now)
        _ = try await kit.runSpanEncodeBatch(handle: handle, now: Self.now)
        #expect(encoder.reattempts >= 1, "the span-encode duty re-attempts the engine before it encodes")

        let expected = "model: \(EncoderModelSeed.modelID) on gpu (fallback: no ANE resources (transient; retry))"
        let statuses = try await kit.drainStatuses(handle)
        #expect(statuses.first { $0.name == DrainStatus.spanEncodeName }?.detail == expected)
        #expect(statuses.first { $0.name == DrainStatus.factVectorsName }?.detail == expected)
        try await kit.close(handle)
    }

    @Test("a placement on each rung of the ladder reports its own unit and reason")
    func reportPerRung() {
        let model = EncoderModelSeed.modelID
        #expect(EncoderPlacementReport(kind: .span, lane: .recall, modelID: model, requestedUnit: .neuralEngine,
                                       placement: .neuralEngine)
            == EncoderPlacementReport(kind: .span, lane: .recall, modelID: model, requestedUnit: .neuralEngine,
                                      unit: .neuralEngine))
        #expect(EncoderPlacementReport(kind: .span, lane: .recall, modelID: model, requestedUnit: .neuralEngine,
                                       placement: .fallback(.gpu, reason: "busy"))
            == EncoderPlacementReport(kind: .span, lane: .recall, modelID: model, requestedUnit: .neuralEngine,
                                      unit: .gpu, fallbackReason: "busy"))
        #expect(EncoderPlacementReport(kind: .span, lane: .recall, modelID: model, requestedUnit: .neuralEngine,
                                       placement: .fallback(.cpu, reason: "busy"))
            == EncoderPlacementReport(kind: .span, lane: .recall, modelID: model, requestedUnit: .neuralEngine,
                                      unit: .cpu, fallbackReason: "busy"))
    }

    @Test("encoderPlacements reports the span encoder's unit and the cross encoder's slot, and the serve line prints them")
    func placementsRead() async throws {
        let kit = GeniusLocusKit()
        await kit.setModelDirectoryResolver(SpyResolver())
        let url = scratchURL()
        let handle = try await kit.provision(newDatabase: try newEstateDatabase(at: url), storage: try sqliteStorageAt(url),
                                             owner: OwnerCredentials(ownerIdentifier: "encoder-placement-read"),
                                             params: glkParams(estateName: "EncoderPlacementReadEstate"))
        let packaged = CrossEncoderProfile.minilmL6.modelID
        // No model directory resolves, so no span encoder loads. A build that
        // can load the cross encoder tried at activation and recorded the
        // failure, so it reads not-loaded with the stage's reason; a build
        // without the trait has no cross entry.
#if MOOTX01_CROSS_ENCODER
        let failed = EncoderPlacementReport(
            kind: .cross, lane: .recall, modelID: packaged, requestedUnit: .neuralEngine, unit: .notLoaded,
            fallbackReason: CrossEncoderStage.Reason.modelUnavailable)
        let failedBulk = EncoderPlacementReport(
            kind: .cross, lane: .bulk, modelID: packaged, requestedUnit: .neuralEngine, unit: .notLoaded,
            fallbackReason: CrossEncoderStage.Reason.modelUnavailable)
        #expect(await kit.encoderPlacements(for: handle) == [failed, failedBulk])
#else
        #expect(await kit.encoderPlacements(for: handle).isEmpty)
#endif

        await kit.registerSpanEncoder(FallbackPlacedEncoder(), for: handle)
        await kit.registerPairScorer(UnitlessPairScorer(), for: handle)
        // Both lanes on the engine by default: the bulk lane shares each encoder and reports its placement.
        let span = EncoderPlacementReport(kind: .span, lane: .recall, modelID: EncoderModelSeed.modelID,
                                          requestedUnit: .neuralEngine, unit: .gpu,
                                          fallbackReason: "no ANE resources (transient; retry)")
        let spanBulk = EncoderPlacementReport(kind: .span, lane: .bulk, modelID: EncoderModelSeed.modelID,
                                              requestedUnit: .neuralEngine, unit: .gpu,
                                              fallbackReason: "no ANE resources (transient; retry)")
        let cross = EncoderPlacementReport(kind: .cross, lane: .recall, modelID: packaged,
                                           requestedUnit: .neuralEngine, unit: .cpu)
        let crossBulk = EncoderPlacementReport(kind: .cross, lane: .bulk, modelID: packaged,
                                               requestedUnit: .neuralEngine, unit: .cpu)
        #expect(await kit.encoderPlacements(for: handle) == [span, spanBulk, cross, crossBulk])

        let uuid = handle.estateUUID.uuidString.lowercased()
        #expect(span.serveLine(estateUUID: handle.estateUUID)
            == "mootx01 encoder: estate \(uuid) \(EncoderModelSeed.modelID) span recall on gpu (requested neural-engine) (fallback: no ANE resources (transient; retry))")
        #expect(cross.serveLine(estateUUID: handle.estateUUID)
            == "mootx01 encoder: estate \(uuid) \(packaged) cross recall on cpu (requested neural-engine)")
        #expect(crossBulk.serveLine(estateUUID: handle.estateUUID)
            == "mootx01 encoder: estate \(uuid) \(packaged) cross bulk on cpu (requested neural-engine)")
        try await kit.close(handle)
    }
}

/// The shared lifecycle vector, read from SynapseKit's fixtures (the Rust
/// tests read the same file).
private func crossEncoderLifecycleVector() throws -> [String: Any] {
    let kits = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let url = kits.appendingPathComponent("SynapseKit/Tests/Fixtures/encoder/cross_encoder_lifecycle.json")
    return try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
}

/// The named timing constants are the vector's values, and the doubling
/// schedule they produce is the vector's schedule. Twin of Rust
/// `cross_encoder_lifecycle_tests::timing_constants_and_retry_schedule_match_the_shared_vector`.
@Test("the cross-encoder timing constants and retry schedule match the shared vector")
func crossEncoderTimingConstantsMatchTheSharedVector() throws {
    let v = try crossEncoderLifecycleVector()
    #expect(CrossEncoderLifecycle.idleUnloadSeconds == (v["idle_unload_seconds"] as? Double))
    #expect(CrossEncoderLifecycle.retryStartSeconds == (v["retry_start_seconds"] as? Double))
    #expect(CrossEncoderLifecycle.retryCapSeconds == (v["retry_cap_seconds"] as? Double))
    let schedule = try #require(v["retry_wait_seconds_by_consecutive_failure"] as? [Double])
    let defaults = CrossEncoderTimings()
    for (index, wait) in schedule.enumerated() {
        #expect(defaults.retryWaitSeconds(afterFailures: index + 1) == wait, "failure \(index + 1)")
    }
}

#if MOOTX01_CROSS_ENCODER
/// A pair scorer that is only loaded and reported, never asked to score.
private struct LoadedPairScorer: PairScorer {
    let profile = CrossEncoderProfile.minilmL6
    let backend = "test-double"
    func score(query: String, spans: [String]) async throws -> [Float] { spans.map { _ in 0 } }
    func computePlacement() async -> ComputePlacement? { .neuralEngine }
}

/// Points the cross model at one fixed directory and finds nothing else.
private struct FixedCrossDirectoryResolver: ModelDirectoryResolving {
    let directory: URL
    func encoderModelDirectory(for modelID: String) -> URL? {
        modelID == CrossEncoderProfile.minilmL6.modelID ? directory : nil
    }
}

private struct SeamFailure: Error {}

@Suite("Encoder activation — the cross encoder lifecycle", .serialized, .scratchDirectory)
struct CrossEncoderLifecycleTests {

    private static let t0 = Date(timeIntervalSince1970: 1_790_000_000)
    private static let profile = CrossEncoderProfile.minilmL6

    /// An estate opened through the activation `wireSubstores` runs.
    private func open(_ kit: GeniusLocusKit, _ name: String) async throws -> EstateHandle {
        let url = scratchURL()
        return try await kit.provision(newDatabase: try newEstateDatabase(at: url), storage: try sqliteStorageAt(url),
                                       owner: OwnerCredentials(ownerIdentifier: name),
                                       params: glkParams(estateName: name))
    }

    private func crossReport(_ kit: GeniusLocusKit, _ handle: EstateHandle) async -> EncoderPlacementReport? {
        await kit.encoderPlacements(for: handle).first { $0.kind == .cross }
    }

    private func notLoaded(_ why: String?) -> EncoderPlacementReport {
        EncoderPlacementReport(kind: .cross, lane: .recall, modelID: Self.profile.modelID,
                               requestedUnit: .neuralEngine, unit: .notLoaded, fallbackReason: why)
    }

    /// Lane at open, model present: the check passed, the lane is on and idle
    /// (not-loaded, no reason) and nothing was loaded. Twin of Rust
    /// `open_with_the_model_present_is_lane_on_and_loads_nothing`.
    @Test("open with the cross model present is lane on and loads nothing")
    func openWithTheModelPresent() async throws {
        let kit = GeniusLocusKit()
        await kit.setModelDirectoryResolver(FixedCrossDirectoryResolver(directory: TestScratch.directory))
        let handle = try await open(kit, "cross-open-on")
        #expect(await kit.crossEncoderLaneState(for: handle) == .on)
        #expect(await crossReport(kit, handle) == notLoaded(nil))
        #expect(await kit.isPairScorerRegistered(for: handle) == false)
        #expect(await kit.crossEncoderLaneLine(for: handle)
            == "mootx01 cross encoder: estate \(handle.estateUUID.uuidString.lowercased()) lane on (\(Self.profile.modelID) checked, loads on first rerank)")
        try await kit.close(handle)
    }

    /// Lane at open, model missing: lane off at open, `model_unavailable`.
    /// Twin of Rust `open_with_the_model_missing_is_lane_off`.
    @Test("open with the cross model missing is lane off")
    func openWithTheModelMissing() async throws {
        let kit = GeniusLocusKit()
        await kit.setModelDirectoryResolver(NilModelDirectoryResolver())
        let handle = try await open(kit, "cross-open-missing")
        #expect(await kit.crossEncoderLaneState(for: handle) == .off)
        #expect(await crossReport(kit, handle) == notLoaded(CrossEncoderStage.Reason.modelUnavailable))
        #expect(await kit.crossEncoderLaneLine(for: handle)
            == "mootx01 cross encoder: estate \(handle.estateUUID.uuidString.lowercased()) lane off (\(Self.profile.modelID) model_unavailable; off until the model is installed)")
        if case .unavailable(let reason) = await kit.pairScorer(profile: Self.profile, for: handle, now: Self.t0) {
            #expect(reason == CrossEncoderStage.Reason.modelUnavailable)
        } else {
            Issue.record("a lane that is off must not load")
        }
        try await kit.close(handle)
    }

    /// Lane at open, files present but the vocabulary hash does not match the
    /// pinned one (the production resolver's integrity check): lane off. Twin
    /// of Rust `open_with_a_model_that_mismatches_its_hash_is_lane_off`.
    @Test("open with a cross model that mismatches its hash is lane off")
    func openWithAMismatchedModel() async throws {
        let root = scratchURL()
        let directory = root.appendingPathComponent("models/\(Self.profile.modelID)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent(Self.profile.artifactName + ".aimodel"),
                                                withIntermediateDirectories: true)
        try Data("not the pinned vocabulary".utf8).write(to: directory.appendingPathComponent("vocab.txt"))
        let kit = GeniusLocusKit()
        await kit.setModelDirectoryResolver(BundledModelDirectoryResolver(dataDirectory: root))
        let handle = try await open(kit, "cross-open-mismatch")
        #expect(await kit.crossEncoderLaneState(for: handle) == .off)
        #expect(await crossReport(kit, handle) == notLoaded(CrossEncoderStage.Reason.modelUnavailable))
        try await kit.close(handle)
    }

    /// After a failed load: temporarily unavailable (not off), reranking is
    /// skipped, and the wait before each retry follows the doubling schedule
    /// to the cap, read off the injected clock. A later success clears it.
    /// Twin of Rust `failed_load_follows_the_retry_schedule_and_a_later_success_clears_it`.
    @Test("a failed cross load follows the retry schedule and a later success clears it")
    func failedLoadFollowsTheRetrySchedule() async throws {
        final class Counter: @unchecked Sendable {
            let lock = NSLock(); var attempts = 0; var healthy = false
        }
        let counter = Counter()
        let kit = GeniusLocusKit()
        await kit.setModelDirectoryResolver(FixedCrossDirectoryResolver(directory: TestScratch.directory))
        let handle = try await open(kit, "cross-retry")
        // 10 s start, 40 s cap: waits 10, 20, 40, 40.
        await kit.setCrossEncoderTimings(CrossEncoderTimings(
            idleUnloadSeconds: 1_000, retryStartSeconds: 10, retryCapSeconds: 40))
        await kit.setTestPairScorerMaker { _, _ in
            counter.lock.lock(); defer { counter.lock.unlock() }
            counter.attempts += 1
            if counter.healthy { return LoadedPairScorer() }
            throw SeamFailure()
        }
        // (clock, attempts after the call): a failure at 0 waits 10 s; the call at 9.999 is skipped;
        // 10 retries and waits 20 s; 29.999 skipped; 30 retries and waits 40 s;
        // 69.999 skipped; 70 retries and waits 40 s (capped, not 80 s); 109.999 skipped.
        for (clock, expected) in [(0.0, 1), (9.999, 1), (10.0, 2), (29.999, 2), (30.0, 3), (69.999, 3), (70.0, 4), (109.999, 4)] {
            let outcome = await kit.pairScorer(profile: Self.profile, for: handle, now: Self.t0.addingTimeInterval(clock))
            guard case .unavailable(let reason) = outcome else { Issue.record("clock \(clock): must be skipped"); continue }
            #expect(reason == CrossEncoderStage.Reason.temporarilyUnavailable, "clock \(clock)")
            #expect(counter.attempts == expected, "attempts at clock \(clock)")
            #expect(await kit.crossEncoderLaneState(for: handle) == .temporarilyUnavailable)
            #expect(await crossReport(kit, handle) == notLoaded(CrossEncoderStage.Reason.temporarilyUnavailable))
        }
        counter.lock.withLock { counter.healthy = true }
        guard case .loaded(_, let cold) = await kit.pairScorer(profile: Self.profile, for: handle, now: Self.t0.addingTimeInterval(110)) else {
            Issue.record("the retry must load"); return
        }
        #expect(cold, "the retry that succeeds is a cold load")
        #expect(await kit.crossEncoderLaneState(for: handle) == .on)
        #expect(await crossReport(kit, handle)?.unit == .neuralEngine)
        try await kit.close(handle)
    }

    /// After the idle time with no rerank the scorer is released (lane still
    /// on, idle) and the next rerank loads it again; a rerank in progress
    /// holds it; a scorer a host registered is never released. Twin of Rust
    /// `idle_release_then_reload_on_the_next_rerank`.
    @Test("an idle cross encoder is released and reloaded by the next rerank")
    func idleReleaseThenReload() async throws {
        final class Loads: @unchecked Sendable { let lock = NSLock(); var count = 0 }
        let loads = Loads()
        let kit = GeniusLocusKit()
        await kit.setModelDirectoryResolver(FixedCrossDirectoryResolver(directory: TestScratch.directory))
        let handle = try await open(kit, "cross-idle")
        await kit.setCrossEncoderTimings(CrossEncoderTimings(
            idleUnloadSeconds: 100, retryStartSeconds: 10, retryCapSeconds: 40))
        await kit.setTestPairScorerMaker { _, _ in
            loads.lock.withLock { loads.count += 1 }
            return LoadedPairScorer()
        }
        func at(_ seconds: TimeInterval) -> Date { Self.t0.addingTimeInterval(seconds) }
        guard case .loaded(_, true) = await kit.pairScorer(profile: Self.profile, for: handle, now: at(0)) else {
            Issue.record("the first rerank loads"); return
        }
        guard case .loaded(_, false) = await kit.pairScorer(profile: Self.profile, for: handle, now: at(50), holding: true) else {
            Issue.record("a resident scorer is not loaded again"); return
        }
        // Idle is counted from the last rerank (50 s). The held rerank blocks a release even past the idle time.
        await kit.releaseIdleCrossEncoders(now: at(500))
        #expect(await kit.isPairScorerRegistered(for: handle), "a rerank in progress holds the scorer")
        await kit.endCrossEncoderUse(for: handle)
        await kit.releaseIdleCrossEncoders(now: at(149.999))
        #expect(await kit.isPairScorerRegistered(for: handle))
        await kit.releaseIdleCrossEncoders(now: at(150))
        #expect(await kit.isPairScorerRegistered(for: handle) == false)
        #expect(await kit.crossEncoderLaneState(for: handle) == .on)
        #expect(await crossReport(kit, handle) == notLoaded(nil))

        guard case .loaded(_, true) = await kit.pairScorer(profile: Self.profile, for: handle, now: at(150.001)) else {
            Issue.record("the rerank after a release loads again"); return
        }
        #expect(loads.lock.withLock { loads.count } == 2)

        // A registered scorer has nothing to reload from and is never released.
        await kit.registerPairScorer(LoadedPairScorer(), for: handle)
        await kit.releaseIdleCrossEncoders(now: .distantFuture.addingTimeInterval(-1))
        #expect(await kit.isPairScorerRegistered(for: handle))
        try await kit.close(handle)
    }
}
#endif

/// A pair scorer with no compute-unit choice and no model: it is never asked
/// to score, only to be reported.
private struct UnitlessPairScorer: PairScorer {
    let profile = CrossEncoderProfile.minilmL6
    let backend = "test-double"
    func score(query: String, spans: [String]) async throws -> [Float] { spans.map { _ in 0 } }
}

@Suite("Encoder activation — no active encoder recorded turns the lane off", .serialized, .scratchDirectory)
struct EncoderLaneOffTests {

    private static let now = Date(timeIntervalSince1970: 1_790_000_000)

    private func spanRows(_ store: VectorStore, _ id: String, _ model: String) async throws -> [SpanVectorRow] {
        (try await store.spanVectors(itemIDs: [id], modelID: model))[id] ?? []
    }

    private func lane(_ kit: GeniusLocusKit, _ handle: EstateHandle, _ name: String) async throws -> DrainStatus {
        try #require(try await kit.drainStatuses(handle).first { $0.name == name })
    }

    @Test("no active encoder_models row: retries request no model, write nothing, keep the debt, never seed")
    func noActiveEncoderRowKeepsTheLaneOff() async throws {
        let spy = SpyResolver()
        let kit = GeniusLocusKit()
        await kit.setModelDirectoryResolver(spy)
        let url = scratchURL()
        let newDatabase = try newEstateDatabase(at: url)
        let storage = try sqliteStorageAt(url)
        let owner = OwnerCredentials(ownerIdentifier: "encoder-lane-off")

        // 1. Provision with provider "encoder": the open seeds the bundled row.
        let handle = try await kit.provision(newDatabase: newDatabase, storage: storage, owner: owner,
                                             params: glkParams(estateName: "EncoderLaneOffEstate"))
        #expect(try await kit.provisionedEmbeddingProvider(for: handle) == GeniusLocusKit.encoderProviderID)
        let registry = EncoderModelStore(storage: storage)
        #expect(try await registry.active()?.modelID == EncoderModelSeed.modelID)

        // 2. Deactivate it: the registry now records no active encoder.
        try await registry.upsert(GeniusLocusKit.defaultEncoderModelRow(isActive: false))
        try #require(try await registry.active() == nil)
        let requestedBefore = spy.requested.count

        // 3. Capture a drawer, file a fact, run the duty cycle and the fact pass.
        let frame = CaptureFrame(content: "encoder lane off drawer content", channel: .typed,
                                 room: "encoder-lane-off", latticeAnchor: .udc("000"),
                                 addedBy: "encoder-lane-off", embeddingModelID: "test-v1")
        let drawer = try await kit.capture(handle, frame, now: Self.now)
        _ = try await kit.captureKGFact(handle, id: "fact-lane-off", subject: "alpha project",
                                        predicate: "is owned by", object: "the beta team",
                                        now: Self.now)
        _ = try await kit.runSpanEncodeBatch(handle: handle, now: Self.now)
        #expect(try await kit.encodeOwedFactVectors(handle, now: Self.now) == 0)

        // 4. Lane off: nothing requested, nothing registered, nothing written.
        #expect(Array(spy.requested.dropFirst(requestedBefore)).isEmpty,
                "a retry with no active encoder recorded requests no model, got \(spy.requested)")
        #expect(await kit.registeredSpanEncoder(for: handle) == nil)
        let store = try #require(await kit.registeredVectorStore(for: handle))
        for model in [EncoderModelSpec.floor.modelID, EncoderModelSeed.modelID] {
            #expect(try await spanRows(store, drawer.id, model).isEmpty, "drawer rows under \(model)")
            #expect(try await spanRows(store, "fact-lane-off", model).isEmpty, "fact rows under \(model)")
        }
        let estate = try await kit.estate(for: handle)
        #expect(try await estate.countSpanIndexDebt() > 0, "the drawer still owes its span rows")
        #expect(try await estate.countFactVectorDebt() > 0, "the fact still owes its two vectors")
        let spanLane = try await lane(kit, handle, DrainStatus.spanEncodeName)
        let factLane = try await lane(kit, handle, DrainStatus.factVectorsName)
        #expect(spanLane.detail == "encoder off: no active encoder recorded")
        #expect(factLane.detail == "encoder off: no active encoder recorded")
        #expect(try await registry.active() == nil, "a retry never seeds the registry")

        // 5. Record the bundled encoder: the next retry requests exactly it.
        #expect(try await kit.seedDefaultEncoderModelIfAbsent(for: handle) == true)
        _ = try await kit.runSpanEncodeBatch(handle: handle, now: Self.now)
        #expect(Array(spy.requested.dropFirst(requestedBefore)) == [EncoderModelSeed.modelID])
        #expect(try await lane(kit, handle, DrainStatus.spanEncodeName).detail == "encoder not loaded")

        // The spy has no model directory, so no encoder loads. Register a stub
        // carrying the recorded row's spec (what a successful load of that row
        // registers) and let the duty pay the debt under the recorded id.
        await kit.registerSpanEncoder(RecordedRowStubEncoder(), for: handle)
        // The provision seeds hint drawers that owe spans too; a batch is
        // `encoder_batch` drawers, so a few cycles clear the whole debt.
        var cycles = 0
        while cycles < 8, try await estate.countSpanIndexDebt() + estate.countFactVectorDebt() > 0 {
            _ = try await kit.runSpanEncodeBatch(handle: handle, now: Self.now)
            cycles += 1
        }
        #expect(try await estate.countSpanIndexDebt() == 0)
        #expect(try await estate.countFactVectorDebt() == 0)
        #expect(try await !spanRows(store, drawer.id, EncoderModelSeed.modelID).isEmpty)
        #expect(try await spanRows(store, "fact-lane-off", EncoderModelSeed.modelID).map(\.index) == [0, 1])
        #expect(try await spanRows(store, drawer.id, EncoderModelSpec.floor.modelID).isEmpty)
        #expect(try await spanRows(store, "fact-lane-off", EncoderModelSpec.floor.modelID).isEmpty)
        #expect(try await lane(kit, handle, DrainStatus.spanEncodeName).detail
                == "model: \(EncoderModelSeed.modelID)")

        try await kit.close(handle)
    }

    @Test("activation on a handle whose storage is gone registers no encoder and requests no model")
    func storageGoneRegistersNothing() async throws {
        let spy = SpyResolver()
        let kit = GeniusLocusKit()
        await kit.setModelDirectoryResolver(spy)
        let url = scratchURL()
        let handle = try await kit.provision(newDatabase: try newEstateDatabase(at: url), storage: try sqliteStorageAt(url),
                                             owner: OwnerCredentials(ownerIdentifier: "encoder-storage-gone"),
                                             params: glkParams(estateName: "EncoderStorageGoneEstate"))
        try await kit.close(handle)
        let requestedBefore = spy.requested.count

        // Close dropped the handle's storage: the seed and the record read
        // both fail, and no substitute model is requested in their place.
        await kit.activateSpanEncoder(for: handle, seedIfAbsent: true)
        #expect(Array(spy.requested.dropFirst(requestedBefore)).isEmpty,
                "no model is requested for a handle with no storage, got \(spy.requested)")
        #expect(await kit.registeredSpanEncoder(for: handle) == nil)
    }

    @Test("lane-off once-set: one entry per open, cleared on close, never set for a handle whose storage is gone")
    func laneOffOnceSetFollowsTheOpen() async throws {
        let kit = GeniusLocusKit()
        await kit.setModelDirectoryResolver(SpyResolver())
        let url = scratchURL()
        let newDatabase = try newEstateDatabase(at: url)
        let storage = try sqliteStorageAt(url)
        let handle = try await kit.provision(newDatabase: newDatabase, storage: storage,
                                             owner: OwnerCredentials(ownerIdentifier: "encoder-lane-off-once"),
                                             params: glkParams(estateName: "EncoderLaneOffOnceEstate"))
        // The open seeded and found the bundled row: nothing recorded yet.
        #expect(await !kit.encoderLaneOffLogged.contains(handle))
        let registry = EncoderModelStore(storage: storage)
        try await registry.upsert(GeniusLocusKit.defaultEncoderModelRow(isActive: false))
        try #require(try await registry.active() == nil)

        // Two retries on the open handle: recorded, and only once.
        await kit.activateSpanEncoder(for: handle, seedIfAbsent: false)
        await kit.activateSpanEncoder(for: handle, seedIfAbsent: false)
        #expect(await kit.encoderLaneOffLogged == [handle])

        // Close clears it.
        try await kit.close(handle)
        #expect(await !kit.encoderLaneOffLogged.contains(handle))

        // A retry that reaches the closed handle (storage gone) must not
        // record it: the once-set would otherwise hold a handle past close.
        await kit.activateSpanEncoder(for: handle, seedIfAbsent: false)
        #expect(await !kit.encoderLaneOffLogged.contains(handle),
                "a handle whose storage is gone is never recorded in the lane-off set")
    }

    @Test("a close racing an in-flight activation leaves the lane-off once-set without the closed handle")
    func closeRacingActivationLeavesNoEntry() async throws {
        let gate = RegistryFailSwitch()
        let kit = GeniusLocusKit()
        await kit.setModelDirectoryResolver(SpyResolver())
        let inner = InMemoryStorage(configuration: EstateConfiguration(estateID: UUID(), backend: .inMemory))
        let handle = try await kit.provision(newDatabase: try await newEstateDatabase(inner),
                                             storage: FailingRegistryStorage(inner: inner, failing: gate),
                                             owner: OwnerCredentials(ownerIdentifier: "encoder-close-race"),
                                             params: glkParams(estateName: "EncoderCloseRaceEstate"),
                                             embeddingModels: [.deterministic])
        #expect(await !kit.encoderLaneOffLogged.contains(handle))

        // Park the activation inside its registry read, then close the estate
        // while it is suspended there.
        await gate.hold()
        let activation = Task { await kit.activateSpanEncoder(for: handle, seedIfAbsent: false) }
        await gate.waitForParkedRead()
        try await kit.close(handle)

        // Resume the read as a failure: the activation lands on the lane-off
        // path after close has cleared the set and dropped the storage.
        await gate.fail()
        await gate.release()
        await activation.value
        #expect(await !kit.encoderLaneOffLogged.contains(handle),
                "an activation that resumes after close never records the closed handle")
    }

    @Test("a frozen open of an estate with no active encoder row requests no model and never seeds")
    func frozenOpenWithNoActiveRowKeepsTheLaneOff() async throws {
        let url = scratchURL()
        let owner = OwnerCredentials(ownerIdentifier: "encoder-frozen-lane-off")
        // Provision (seeds the bundled row), switch the row off, close.
        do {
            let kit = GeniusLocusKit()
            let newDatabase = try newEstateDatabase(at: url)
            let storage = try sqliteStorageAt(url)
            let handle = try await kit.provision(newDatabase: newDatabase, storage: storage, owner: owner,
                                                 params: glkParams(estateName: "EncoderFrozenLaneOffEstate"))
            try await EncoderModelStore(storage: storage)
                .upsert(GeniusLocusKit.defaultEncoderModelRow(isActive: false))
            try await kit.close(handle)
        }

        // Frozen (read-preserving) open: `wireSubstores` activates with
        // `seedIfAbsent: !frozen`, so the registry is read as it stands.
        let spy = SpyResolver()
        let kit = GeniusLocusKit()
        await kit.setModelDirectoryResolver(spy)
        let storage = try sqliteStorageAt(url)
        let handle = try await kit.open(storage: storage, owner: owner,
                                        identityKeyStore: InMemoryEstateIdentityKeyStore(), frozen: true)
        try await kit.wireGLKSubstores(for: handle, backingStorage: storage,
                                       embeddingModels: [.deterministic], frozen: true, now: Self.now)

        #expect(try await kit.provisionedEmbeddingProvider(for: handle) == GeniusLocusKit.encoderProviderID)
        // The open loads no model. A build with the CrossEncoder trait CHECKS
        // the cross model's files (one resolver lookup for the cross model's
        // id, no load); no span model is requested and no scorer is resident.
        #expect(spy.requested.allSatisfy { $0 == CrossEncoderProfile.minilmL6.modelID },
                "a frozen open with no active row requests no span model, got \(spy.requested)")
        #expect(await kit.isPairScorerRegistered(for: handle) == false, "a frozen open loads no cross encoder")
        #expect(await kit.registeredSpanEncoder(for: handle) == nil)
        #expect(try await EncoderModelStore(storage: storage).active() == nil, "a frozen open never seeds")
        #expect(try await lane(kit, handle, DrainStatus.spanEncodeName).detail
                == "encoder off: no active encoder recorded")
        #expect(try await lane(kit, handle, DrainStatus.factVectorsName).detail
                == "encoder off: no active encoder recorded")
        try await kit.close(handle)
    }

    @Test("an open handle whose encoder registry cannot be read keeps the lane off and reads unreadable")
    func unreadableRegistryKeepsTheLaneOff() async throws {
        let spy = SpyResolver()
        let failing = RegistryFailSwitch()
        let kit = GeniusLocusKit()
        await kit.setModelDirectoryResolver(spy)
        let inner = InMemoryStorage(configuration: EstateConfiguration(estateID: UUID(), backend: .inMemory))
        // Provisioned over the wrapper, it is the storage the kit retains, so
        // the kit's own registry read goes through it. Reads pass until the
        // switch fails them, so the provision seeds as usual.
        let handle = try await kit.provision(newDatabase: try await newEstateDatabase(inner),
                                             storage: FailingRegistryStorage(inner: inner, failing: failing),
                                             owner: OwnerCredentials(ownerIdentifier: "encoder-unreadable"),
                                             params: glkParams(estateName: "EncoderUnreadableEstate"),
                                             embeddingModels: [.deterministic])
        let requestedBefore = spy.requested.count

        await failing.fail()
        await kit.activateSpanEncoder(for: handle, seedIfAbsent: false)
        #expect(Array(spy.requested.dropFirst(requestedBefore)).isEmpty,
                "an unreadable registry requests no model, got \(spy.requested)")
        #expect(await kit.registeredSpanEncoder(for: handle) == nil)
        #expect(await kit.encoderLaneOffLogged == [handle], "an open handle's unreadable registry is recorded")
        #expect(try await lane(kit, handle, DrainStatus.spanEncodeName).detail
                == "encoder off: active encoder record unreadable")
        #expect(try await lane(kit, handle, DrainStatus.factVectorsName).detail
                == "encoder off: active encoder record unreadable")
        try await kit.close(handle)
    }
}

/// Fails every `encoder_models` read once `fail()` is called; reads pass
/// before that, so provisioning seeds and reads the registry as usual.
/// `hold()` parks every later `encoder_models` read in `gate()` until
/// `release()`, so a test can run `close` while an activation is suspended
/// in its registry read.
private actor RegistryFailSwitch {
    private(set) var failing = false
    private var holding = false
    private var parked: [CheckedContinuation<Void, Never>] = []
    func fail() { failing = true }
    func hold() { holding = true }
    func gate() async {
        guard holding else { return }
        await withCheckedContinuation { parked.append($0) }
    }
    /// Returns once at least one read is parked in `gate()`.
    func waitForParkedRead() async {
        while parked.isEmpty { await Task.yield() }
    }
    func release() {
        holding = false
        let waiting = parked
        parked = []
        waiting.forEach { $0.resume() }
    }
}

/// A row store whose `encoder_models` reads throw while its switch is
/// failing and which forwards every other call.
private struct FailingRegistryRowStore: RowStore {
    let inner: any RowStore
    let failing: RegistryFailSwitch

    private func check(_ table: String) async throws {
        guard table == "encoder_models" else { return }
        await failing.gate()
        if await failing.failing {
            throw StorageError.backendUnavailable(reason: "encoder registry unreadable")
        }
    }

    func insert(table: String, values: [String: TypedValue]) async throws -> RowHandle {
        try await inner.insert(table: table, values: values)
    }
    func upsert(table: String, values: [String: TypedValue], conflictColumns: [String]) async throws -> RowHandle {
        try await inner.upsert(table: table, values: values, conflictColumns: conflictColumns)
    }
    func update(table: String, values: [String: TypedValue], where predicate: StoragePredicate) async throws -> Int {
        try await inner.update(table: table, values: values, where: predicate)
    }
    func delete(table: String, where predicate: StoragePredicate) async throws -> Int {
        try await inner.delete(table: table, where: predicate)
    }
    func query(table: String, where predicate: StoragePredicate?, orderBy: [OrderClause],
               limit: Int?, offset: Int?) async throws -> [StorageRow] {
        try await check(table)
        return try await inner.query(table: table, where: predicate, orderBy: orderBy, limit: limit, offset: offset)
    }
    func query(table: String, where predicate: StoragePredicate?, orderBy: [OrderClause],
               limit: Int?, offset: Int?, columns: [String]?) async throws -> [StorageRow] {
        try await check(table)
        return try await inner.query(table: table, where: predicate, orderBy: orderBy, limit: limit,
                                     offset: offset, columns: columns)
    }
    func count(table: String, where predicate: StoragePredicate?) async throws -> Int {
        try await inner.count(table: table, where: predicate)
    }
}

/// An estate storage whose row store is a `FailingRegistryRowStore`.
private final class FailingRegistryStorage: Storage {
    // A final class, not a struct: SynapseKit's shared VectorStore is keyed on the
    // Storage instance, so a decorator that reaches
    // CorpusKit or SynapseKit must have reference identity.
    let inner: any Storage
    let failing: RegistryFailSwitch

    init(inner: any Storage, failing: RegistryFailSwitch) {
        self.inner = inner
        self.failing = failing
    }

    var configuration: EstateConfiguration { inner.configuration }
    var rowStore: any RowStore { FailingRegistryRowStore(inner: inner.rowStore, failing: failing) }
    var blobStore: any BlobStore { inner.blobStore }
    var auditLog: any AuditLog { inner.auditLog }
    var observer: any StorageObserver { inner.observer }
    func open(schema: SchemaDeclaration) async throws { try await inner.open(schema: schema) }
    func openExisting(schema: SchemaDeclaration) async throws { try await inner.openExisting(schema: schema) }
    func tableExists(_ name: String) async throws -> Bool { try await inner.tableExists(name) }
    func schemaLedgerVersion(for kitID: String) async throws -> SchemaLedgerVersion { try await inner.schemaLedgerVersion(for: kitID) }
    func hasNoTables() async throws -> Bool { try await inner.hasNoTables() }
    func close() async { await inner.close() }
    func transaction<T: Sendable>(
        isolation: IsolationLevel,
        _ block: @Sendable (any StorageTransaction) async throws -> T
    ) async throws -> T {
        try await inner.transaction(isolation: isolation, block)
    }
    func currentSchemaVersion() async throws -> Int { try await inner.currentSchemaVersion() }
    func currentSchemaVersion(for kitID: String) async throws -> Int {
        try await inner.currentSchemaVersion(for: kitID)
    }
    func renameSchemaKit(from oldKitID: String, to newKitID: String) async throws -> SchemaKitRenameOutcome {
        try await inner.renameSchemaKit(from: oldKitID, to: newKitID)
    }
    func migrate(to schema: SchemaDeclaration) async throws { try await inner.migrate(to: schema) }
}


/// An encoder placed on the unit it was asked for, or on a stated fallback.
private final class UnitPlacedEncoder: SpanEncoder, @unchecked Sendable {
    let spec = EncoderModelSpec(row: GeniusLocusKit.defaultEncoderModelRow(isActive: true))
    let placement: ComputePlacement
    init(_ placement: ComputePlacement) { self.placement = placement }
    private func vector() -> [Float] {
        var v = [Float](repeating: 0, count: spec.dim)
        v[0] = 1
        return v
    }
    func encodeQuery(_ text: String) async throws -> [Float] { vector() }
    func encodeSpans(_ spans: [String]) async throws -> [[Float]] { spans.map { _ in vector() } }
    func computePlacement() async -> ComputePlacement? { placement }
}

/// Counts the bulk builds and records the unit each asked for.
private final class BulkBuilds: @unchecked Sendable {
    private let lock = NSLock()
    private var units: [ComputePlacement.Unit] = []
    var requested: [ComputePlacement.Unit] { lock.withLock { units } }
    func build(_ spec: EncoderModelSpec, _ unit: ComputePlacement.Unit) -> any SpanEncoder {
        lock.withLock { units.append(unit) }
        return UnitPlacedEncoder(.on(unit))
    }
}

@Suite("Encoder compute units — the estate's encoder settings", .scratchDirectory)
struct EncoderComputeUnitsTests {

    private func parse(_ text: String) throws -> EncoderComputeUnits {
        try EncoderComputeUnits.parse(configData: Data(text.utf8))
    }

    @Test("absent file, section or key is neural-engine for both lanes; each unit reads; a bad value is refused with the key named")
    func parseTheSettings() throws {
        let missing = TestScratch.directory.appendingPathComponent("no-settings-\(UUID().uuidString)")
        #expect(try EncoderComputeUnits.read(settingsDirectory: missing) == .default)
        #expect(try parse(#"{"fact_extraction":{}}"#) == .default)
        #expect(try parse(#"{"encoder":{}}"#) == .default)
        for unit in ComputePlacement.Unit.allCases {
            #expect(try parse(#"{"encoder":{"compute_unit":"\#(unit.rawValue)"}}"#)
                == EncoderComputeUnits(compute: unit, bulk: .neuralEngine))
            #expect(try parse(#"{"encoder":{"bulk_compute_unit":"\#(unit.rawValue)"}}"#)
                == EncoderComputeUnits(compute: .neuralEngine, bulk: unit))
        }
        for (text, reason) in [
            (#"{"encoder":{"compute_unit":"neural_engine"}}"#, "encoder.compute_unit must be neural-engine, gpu or cpu"),
            (#"{"encoder":{"bulk_compute_unit":"metal"}}"#, "encoder.bulk_compute_unit must be neural-engine, gpu or cpu"),
            (#"{"encoder":{"bulk_compute_unit":1}}"#, "encoder.bulk_compute_unit must be neural-engine, gpu or cpu"),
            (#"{"encoder":"gpu"}"#, "encoder configuration must be an object"),
            (#"[1]"#, "encoder configuration must be an object"),
            (#"{"encoder":{"compute_unit":"gpu",}}"#, "encoder configuration must be an object"),
            (#"{"encoder":{"compute_unit":"gpu","compute_unit":"cpu"}}"#, "encoder configuration repeats a key"),
        ] {
            #expect(throws: EncoderComputeUnits.Refusal(description: reason)) { try parse(text) }
        }
    }

    @Test("matching units share one encoder: the bulk lane gets the recall lane's and nothing else loads")
    func matchingUnitsShareOneEncoder() async throws {
        let kit = GeniusLocusKit()
        await kit.setModelDirectoryResolver(SpyResolver())
        let url = scratchURL()
        let handle = try await kit.provision(newDatabase: try newEstateDatabase(at: url), storage: try sqliteStorageAt(url),
                                             owner: OwnerCredentials(ownerIdentifier: "units-shared"),
                                             params: glkParams(estateName: "UnitsSharedEstate"))
        let builds = BulkBuilds()
        await kit.setTestBulkSpanEncoderMaker { spec, unit in builds.build(spec, unit) }
        await kit.setEncoderComputeUnits(EncoderComputeUnits(compute: .gpu, bulk: .gpu))
        let recall = UnitPlacedEncoder(.on(.gpu))
        await kit.registerSpanEncoder(recall, for: handle)
        let bulk = try #require(await kit.spanEncoder(for: handle, lane: .bulk))
        #expect((unwatchedSpanEncoder(bulk) as? UnitPlacedEncoder) === recall)
        #expect(builds.requested.isEmpty)
        try await kit.close(handle)
    }

    @Test("a different bulk unit gets a distinct encoder on that unit, once, released when the span-encode queue drains")
    func aDifferentBulkUnitGetsItsOwnEncoder() async throws {
        let kit = GeniusLocusKit()
        await kit.setModelDirectoryResolver(SpyResolver())
        let url = scratchURL()
        let handle = try await kit.provision(newDatabase: try newEstateDatabase(at: url), storage: try sqliteStorageAt(url),
                                             owner: OwnerCredentials(ownerIdentifier: "units-bulk"),
                                             params: glkParams(estateName: "UnitsBulkEstate"))
        let builds = BulkBuilds()
        await kit.setTestBulkSpanEncoderMaker { spec, unit in builds.build(spec, unit) }
        await kit.setEncoderComputeUnits(EncoderComputeUnits(compute: .neuralEngine, bulk: .gpu))
        let recall = UnitPlacedEncoder(.neuralEngine)
        await kit.registerSpanEncoder(recall, for: handle)
        #expect((unwatchedSpanEncoder(await kit.spanEncoder(for: handle, lane: .recall)) as? UnitPlacedEncoder) === recall)
        let first = try #require(await kit.spanEncoder(for: handle, lane: .bulk))
        let again = try #require(await kit.spanEncoder(for: handle, lane: .bulk))
        let built = try #require(unwatchedSpanEncoder(first) as? UnitPlacedEncoder)
        #expect(built !== recall)
        #expect(built === (unwatchedSpanEncoder(again) as? UnitPlacedEncoder), "one bulk program, built once")
        #expect(builds.requested == [.gpu])
        #expect(await first.computePlacement() == .on(.gpu))

        // The estate opens owing span work; the bulk encoder stays while it is owed and is
        // released by the drain that leaves the span-encode queue empty.
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        var remaining = try await kit.dutyDebt(.spanEncode, in: handle, now: now)
        #expect(remaining > 0)
        for _ in 0..<10 where remaining > 0 {
            #expect(await kit.encoderPlacements(for: handle).first { $0.kind == .span && $0.lane == .bulk }?.unit == .gpu)
            _ = try await kit.enqueueDuty(.spanEncode, in: handle, now: now)
            remaining = try await kit.drainDuty(.spanEncode, in: handle, now: now).remainingDebt
        }
        #expect(remaining == 0)
        let reports = await kit.encoderPlacements(for: handle)
        #expect(reports.first { $0.kind == .span && $0.lane == .bulk }
            == EncoderPlacementReport(kind: .span, lane: .bulk, modelID: EncoderModelSeed.modelID,
                                      requestedUnit: .gpu, unit: .notLoaded))
        let rebuilt = try #require(await kit.spanEncoder(for: handle, lane: .bulk))
        #expect(try #require(unwatchedSpanEncoder(rebuilt) as? UnitPlacedEncoder) !== built)
        #expect(builds.requested == [.gpu, .gpu])
        try await kit.close(handle)
    }

    @Test("two concurrent bulk requests share one load, and the fact-vector pass releases the bulk encoder when it ends")
    func concurrentBulkRequestsShareOneLoad() async throws {
        let kit = GeniusLocusKit()
        await kit.setModelDirectoryResolver(SpyResolver())
        let url = scratchURL()
        let handle = try await kit.provision(newDatabase: try newEstateDatabase(at: url), storage: try sqliteStorageAt(url),
                                             owner: OwnerCredentials(ownerIdentifier: "units-concurrent"),
                                             params: glkParams(estateName: "UnitsConcurrentEstate"))
        let builds = BulkBuilds()
        let (release, makerGate) = AsyncStream<Void>.makeStream()
        defer { makerGate.finish() }
        await kit.setTestBulkSpanEncoderMaker { spec, unit in
            for await _ in release {}
            return builds.build(spec, unit)
        }
        await kit.setEncoderComputeUnits(EncoderComputeUnits(compute: .neuralEngine, bulk: .cpu))
        await kit.registerSpanEncoder(UnitPlacedEncoder(.neuralEngine), for: handle)
        let (started, requestStarted) = AsyncStream<Void>.makeStream()
        /// Signals on the kit's executor, then enters the request without an intervening suspension.
        @Sendable func request(_ isolatedKit: isolated GeniusLocusKit) async -> (any SpanEncoder)? {
            requestStarted.yield(())
            return await isolatedKit.spanEncoder(for: handle, lane: .bulk)
        }
        async let first = request(kit)
        async let second = request(kit)
        var requests = started.makeAsyncIterator()
        _ = await requests.next()
        _ = await requests.next()
        makerGate.finish()
        let (a, b) = await (first, second)
        #expect(try #require(unwatchedSpanEncoder(a) as? UnitPlacedEncoder) === (unwatchedSpanEncoder(b) as? UnitPlacedEncoder))
        #expect(builds.requested == [.cpu], "one load for both requests")
        _ = try await kit.encodeOwedFactVectors(handle, now: Date(timeIntervalSince1970: 1_790_000_000))
        #expect(await kit.encoderPlacements(for: handle).first { $0.kind == .span && $0.lane == .bulk }?.unit == .notLoaded)
        try await kit.close(handle)
    }

    @Test("the span-encode drain names the bulk lane's unit, or that the bulk encoder is not loaded")
    func drainStatusNamesTheBulkUnit() async throws {
        let kit = GeniusLocusKit()
        await kit.setModelDirectoryResolver(SpyResolver())
        let url = scratchURL()
        let handle = try await kit.provision(newDatabase: try newEstateDatabase(at: url), storage: try sqliteStorageAt(url),
                                             owner: OwnerCredentials(ownerIdentifier: "units-drain"),
                                             params: glkParams(estateName: "UnitsDrainEstate"))
        await kit.setTestBulkSpanEncoderMaker { _, unit in UnitPlacedEncoder(.on(unit)) }
        await kit.setEncoderComputeUnits(EncoderComputeUnits(compute: .neuralEngine, bulk: .gpu))
        await kit.registerSpanEncoder(UnitPlacedEncoder(.neuralEngine), for: handle)
        func detail() async throws -> String? {
            try await kit.drainStatuses(handle).first { $0.name == DrainStatus.spanEncodeName }?.detail
        }
        #expect(try await detail() == "model: \(EncoderModelSeed.modelID) on gpu (bulk lane, not loaded)")
        _ = await kit.spanEncoder(for: handle, lane: .bulk)
        #expect(try await detail() == "model: \(EncoderModelSeed.modelID) on gpu")
        try await kit.close(handle)
    }

    @Test("the status reports each lane's requested unit and the unit it runs on after a forced fallback")
    func statusCarriesTheEffectiveUnitAfterAFallback() async throws {
        let kit = GeniusLocusKit()
        await kit.setModelDirectoryResolver(SpyResolver())
        let url = scratchURL()
        let handle = try await kit.provision(newDatabase: try newEstateDatabase(at: url), storage: try sqliteStorageAt(url),
                                             owner: OwnerCredentials(ownerIdentifier: "units-status"),
                                             params: glkParams(estateName: "UnitsStatusEstate"))
        // The bulk lane asked for the GPU and fell back to the CPU.
        await kit.setTestBulkSpanEncoderMaker { _, _ in UnitPlacedEncoder(.fallback(.cpu, reason: "no GPU")) }
        await kit.setEncoderComputeUnits(EncoderComputeUnits(compute: .neuralEngine, bulk: .gpu))
        await kit.registerSpanEncoder(UnitPlacedEncoder(.neuralEngine), for: handle)
        _ = await kit.spanEncoder(for: handle, lane: .bulk)
        let span = await kit.encoderPlacements(for: handle).filter { $0.kind == .span }
        let bulk = EncoderPlacementReport(kind: .span, lane: .bulk, modelID: EncoderModelSeed.modelID,
                                          requestedUnit: .gpu, unit: .cpu, fallbackReason: "no GPU")
        #expect(span == [
            EncoderPlacementReport(kind: .span, lane: .recall, modelID: EncoderModelSeed.modelID,
                                   requestedUnit: .neuralEngine, unit: .neuralEngine),
            bulk,
        ])
        #expect(bulk.serveLine(estateUUID: handle.estateUUID)
            == "mootx01 encoder: estate \(handle.estateUUID.uuidString.lowercased()) \(EncoderModelSeed.modelID) span bulk on cpu (requested gpu) (fallback: no GPU)")
        try await kit.close(handle)
    }
}
