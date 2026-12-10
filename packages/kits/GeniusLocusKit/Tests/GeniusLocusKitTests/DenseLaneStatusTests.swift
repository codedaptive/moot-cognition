// DenseLaneStatusTests.swift
// Over 300 lines: its suites share file-scope helpers (CapturingSink, t0) whose names RecallDirectorDegradationTests.swift and HydrateRoundTripTests.swift declare differently; splitting needs a rename.
//
// Tests for the dense float lane (Lane D) observable degradation contract in
// the GLK RecallDirector (Step 4.5) and the FloatLaneOutcome consumption path.
//
// §1 Dark lane explainer: unionBest result carries a non-nil denseLaneStatus
//    when the dense lane is dark. Every dark reason carries an explicit tag:
//    - No corpus: "dark:noCorpus".
//    - Corpus present, empty/nil query: "dark:emptyQuery".
//    - Corpus + query, but lane dark: "dark:noFloatRows", "dark:providerOptOut", etc.
//    - Lane ran and returned hits: nil (the ONLY nil case).
// §2 Dark lane counter: glk.recall.dense_lane_dark counter moves when lane is
//    dark in a unionBest recall.
// §3 Hit path: denseLaneStatus is nil when the lane ran and produced hits.
// §4 Other modes: locusOnly, corpusOnly (degraded), hybrid carry nil
//    denseLaneStatus (these modes do not attempt the dense float lane).
// §5 Counter not emitted when monitoring is disabled.
// §6 storeError force-proof: full chain assert via _testForceFloatStoreError seam.
//
// §3 and §4 live in DenseLaneHappyPathTests.swift and DenseLaneOtherModesTests.swift;
// the drain-lane, signal-log and empty-reindex suites in DerivedSignalDrainLaneTests.swift,
// RecallSignalLogTests.swift and EmptyReindexDrainStatusTests.swift. They share the helpers below.
//
// INTELLECTUS LOCK: all tests that toggle Intellectus or call GLK methods that
// cross telemetry emit sites (open, recall) hold withIntellectusLock for their
// entire duration.

// Whole-record float lane tests.
import Testing
import Foundation
import LocusKit
import CorpusKit
import CorpusKitProviders
import CorpusKitWholeRecordDense
@testable import CorpusKit
import SynapseKit
import PersistenceKit
import PersistenceKitInMemory
import IntellectusLib
import GeniusLocusKitMigrations
import GeniusLocusKitTestSupport
@testable import GeniusLocusKit

// MARK: - Helpers

private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

/// Open an estate and register a deterministic Corpus with no indexed content.
/// The deterministic provider supports embedFloat (returns 32 floats), but the
/// float row store is empty → floatNearest returns .unavailableNoFloatRows.
func openEstateWithDeterministicCorpusNoIngest() async throws
    -> (kit: GeniusLocusKit, handle: EstateHandle) {
    let kit = GeniusLocusKit()
    let owner = OwnerCredentials(ownerIdentifier: "dense-lane-noingest-owner")
    let config = EstateConfiguration(estateID: UUID(), backend: .inMemory)
    let storage = InMemoryStorage(configuration: config)
    _ = try await LocusKit.Estate.create(storage: storage, owner: owner)
    let handle = try await kit.open(storage: storage, owner: owner)

    try await kit.registerCorpus(try await attachedCorpus(kit, handle), for: handle)

    return (kit: kit, handle: handle)
}

/// Open an estate, capture a drawer, register a float-capable corpus with
/// that drawer indexed. This is the happy path where the dense lane fires.
func openEstateWithFloatCorpusAndIngest() async throws
    -> (kit: GeniusLocusKit, handle: EstateHandle, drawer: LocusKit.Drawer) {
    let kit = GeniusLocusKit()
    let owner = OwnerCredentials(ownerIdentifier: "dense-lane-float-owner")
    let config = EstateConfiguration(estateID: UUID(), backend: .inMemory)
    let storage = InMemoryStorage(configuration: config)
    _ = try await LocusKit.Estate.create(storage: storage, owner: owner)
    let handle = try await kit.open(storage: storage, owner: owner)

    let frame = CaptureFrame(
        content: "dense float lane test content for embedding recall",
        channel: .typed,
        room: "dense-lane-tests",
        latticeAnchor: .udc("000"),
        addedBy: "dense-lane-tests",
        embeddingModelID: "test-model-v1"
    )
    let drawer = try await kit.capture(handle, frame, now: t0)

    let corpus = try await attachedCorpus(
        kit, handle, models: [.lsa(provider: HashFloatProvider(modelID: "test-miniLM-v1"))])
    try await corpus.indexContent(id: drawer.id, now: t0)
    try await kit.registerCorpus(corpus, for: handle)

    return (kit: kit, handle: handle, drawer: drawer)
}

/// Recall frame that matches every active row in the test estate.
func recallAllActive() -> RecallFrame {
    RecallFrame(
        filterChain: [.unconfirmed],
        hydrationLevel: .structured,
        ordering: .byEventTimeDesc
    )
}

private final class CapturingSink: StatsSink, @unchecked Sendable {
    private let lock = NSLock()
    private var _samples: [StatSample] = []

    func receive(_ sample: StatSample) {
        lock.lock()
        _samples.append(sample)
        lock.unlock()
    }

    func count(name: String) -> Int {
        lock.lock(); defer { lock.unlock() }
        return _samples.filter {
            if case let .metric(n, _, _, _) = $0 { return n == name }
            return false
        }.count
    }
}

// MARK: - §1 Dark lane explainer

@Suite("§1 DenseLaneStatus — explainer marker in GLKRecallResult", .serialized)
struct DenseLaneExplainerTests {

    /// unionBest with no corpus registered: dense lane was never attempted →
    /// denseLaneStatus must carry "dark:noCorpus" so callers can distinguish
    /// "lane never attempted" from "lane ran and returned hits" (nil).
    @Test("denseLaneStatus is dark:noCorpus when no corpus is registered")
    func denseLaneStatusDarkNoCorpusWhenNoCorpus() async throws {
        let (kit, handle) = try await openBareEstate()
        let request = GLKRecallRequest(
            frame: recallAllActive(),
            mode: .unionBest,
            scoring: .rrf,
            limit: 5,
            fallback: .failClosed,
            queryText: "dense float lane test",
            origin: .internal
        )
        let result = try await kit.recall(handle, request)
        #expect(result.denseLaneStatus == "dark:noCorpus",
            "denseLaneStatus must be 'dark:noCorpus' when no corpus is registered; got '\(result.denseLaneStatus ?? "nil")'")
    }

    /// unionBest with no corpus + empty query → denseLaneStatus must be
    /// "dark:noCorpus" (the no-corpus check fires first; same outer guard).
    @Test("denseLaneStatus is dark:noCorpus when no corpus and empty query text")
    func denseLaneStatusDarkNoCorpusEmptyQuery() async throws {
        let (kit, handle) = try await openBareEstate()
        let request = GLKRecallRequest(
            frame: recallAllActive(),
            mode: .unionBest,
            scoring: .rrf,
            limit: 5,
            fallback: .failClosed,
            queryText: "",   // empty query
            origin: .internal
        )
        let result = try await kit.recall(handle, request)
        #expect(result.denseLaneStatus == "dark:noCorpus",
            "denseLaneStatus must be 'dark:noCorpus' when no corpus (no-corpus check fires first); got '\(result.denseLaneStatus ?? "nil")'")
    }

    /// unionBest with corpus registered but query text nil → denseLaneStatus
    /// must be "dark:emptyQuery" so callers can distinguish "lane never
    /// attempted due to missing query" from "lane ran and returned hits".
    @Test("denseLaneStatus is dark:emptyQuery when corpus registered and query text is nil")
    func denseLaneStatusDarkEmptyQueryWhenQueryTextNil() async throws {
        let (kit, handle) = try await openEstateWithDeterministicCorpusNoIngest()
        let request = GLKRecallRequest(
            frame: recallAllActive(),
            mode: .unionBest,
            scoring: .rrf,
            limit: 5,
            fallback: .failClosed,
            queryText: nil,  // no query text
            origin: .internal
        )
        let result = try await kit.recall(handle, request)
        #expect(result.denseLaneStatus == "dark:emptyQuery",
            "denseLaneStatus must be 'dark:emptyQuery' when corpus registered but no query; got '\(result.denseLaneStatus ?? "nil")'")
    }

    /// unionBest with a deterministic corpus + nothing indexed: corpus is registered, the
    /// lane is attempted, embedFloat succeeds but no float rows exist →
    /// denseLaneStatus must carry "dark:noFloatRows".
    @Test("denseLaneStatus is dark:noFloatRows when corpus registered but no float rows")
    func denseLaneStatusDarkNoFloatRowsWhenEmptyCorpus() async throws {
        let (kit, handle) = try await openEstateWithDeterministicCorpusNoIngest()
        let request = GLKRecallRequest(
            frame: recallAllActive(),
            mode: .unionBest,
            scoring: .rrf,
            limit: 5,
            fallback: .failClosed,
            queryText: "dense float lane test",
            origin: .internal
        )
        let result = try await kit.recall(handle, request)

        // The deterministic provider embeds the query to 32 floats but the store
        // has no indexed documents → .unavailableNoFloatRows → "dark:noFloatRows".
        #expect(result.denseLaneStatus == "dark:noFloatRows",
            "denseLaneStatus must be 'dark:noFloatRows' for empty corpus; got '\(result.denseLaneStatus ?? "nil")'")
    }
}

// MARK: - §2 Dark lane counter

@Suite("§2 DenseLaneStatus — glk.recall.dense_lane_dark counter", .serialized)
struct DenseLaneCounterTests {

    /// glk.recall.dense_lane_dark must be emitted when the lane is dark in a
    /// unionBest recall with monitoring enabled.
    @Test("dense_lane_dark counter moves when lane is dark in unionBest")
    func denseLaneDarkCounterMovesWhenDark() async throws {
        try await withIntellectusLock {
            let sink = CapturingSink()
            Intellectus.install(sink: sink)
            Intellectus.setEnabled(true)
            defer {
                Intellectus.setEnabled(false)
                Intellectus.install(sink: NoOpSink.shared)
            }

            let (kit, handle) = try await openEstateWithDeterministicCorpusNoIngest()
            let request = GLKRecallRequest(
                frame: recallAllActive(),
                mode: .unionBest,
                scoring: .rrf,
                limit: 5,
                fallback: .failClosed,
                queryText: "dense float lane test",
                origin: .internal
            )
            _ = try await kit.recall(handle, request)

            let darkCount = sink.count(name: "glk.recall.dense_lane_dark")
            #expect(darkCount >= 1,
                "glk.recall.dense_lane_dark must be emitted at least once; got \(darkCount)")

            // corpus.float_lane.dark_no_rows must also have been emitted by CorpusKit.
            let ckDarkRows = sink.count(name: "corpus.float_lane.dark_no_rows")
            #expect(ckDarkRows >= 1,
                "corpus.float_lane.dark_no_rows must be emitted by CorpusKit; got \(ckDarkRows)")
        }
    }

    /// When monitoring is disabled, dense_lane_dark must NOT be emitted.
    @Test("dense_lane_dark counter not emitted when monitoring is disabled")
    func denseLaneDarkCounterNotEmittedWhenMonitoringOff() async throws {
        try await withIntellectusLock {
            let sink = CapturingSink()
            Intellectus.install(sink: sink)
            Intellectus.setEnabled(false)
            defer {
                Intellectus.install(sink: NoOpSink.shared)
            }

            let (kit, handle) = try await openEstateWithDeterministicCorpusNoIngest()
            let request = GLKRecallRequest(
                frame: recallAllActive(),
                mode: .unionBest,
                scoring: .rrf,
                limit: 5,
                fallback: .failClosed,
                queryText: "test",
                origin: .internal
            )
            _ = try await kit.recall(handle, request)

            let darkCount = sink.count(name: "glk.recall.dense_lane_dark")
            #expect(darkCount == 0,
                "dense_lane_dark must not be emitted when monitoring is disabled; got \(darkCount)")
        }
    }
}

// MARK: - §6 storeError force-proof

/// Full-chain proof for the storeError path.
///
/// Uses the `_testForceFloatStoreError(_:)` seam (internal API, accessible via
/// `@testable import CorpusKit`) to force the storeError outcome on the next
/// `floatNearest` call. Asserts the complete chain:
///  1. `denseLaneStatus == "dark:storeError"`
///  2. The query survives — hits are present from locus/BM25/Hamming lanes.
///  3. No fake `.vectorDense` evidence appears on any hit.
@Suite("§6 DenseLaneStatus — storeError force-proof", .serialized)
struct DenseLaneStoreErrorTests {

    /// Captures a drawer, registers a float-capable corpus, indexes the drawer,
    /// then forces a storeError on the next floatNearest call and runs UnionBest recall.
    @Test("storeError: denseLaneStatus dark:storeError, query survives, no fake vectorDense evidence")
    func storeErrorFullChain() async throws {
        try await withIntellectusLock {
            // Capturing sink: the chain sentence is status + COUNTER + no fake
            // evidence — the counter assertion is part of the contract, not an
            // optional extra (gate-2 round-2 scoring).
            let sink = CapturingSink()
            Intellectus.install(sink: sink)
            Intellectus.setEnabled(true)
            defer {
                Intellectus.setEnabled(false)
                Intellectus.install(sink: NoOpSink.shared)
            }

            let kit = GeniusLocusKit()
            let owner = OwnerCredentials(ownerIdentifier: "dense-lane-store-error-owner")
            let config = EstateConfiguration(estateID: UUID(), backend: .inMemory)
            let storage = InMemoryStorage(configuration: config)
            _ = try await LocusKit.Estate.create(storage: storage, owner: owner)
            let handle = try await kit.open(storage: storage, owner: owner)

            // Capture a drawer so locus/BM25/Hamming lanes have content to return.
            let frame = CaptureFrame(
                content: "store error chain test content photosynthesis recall",
                channel: .typed,
                room: "store-error-tests",
                latticeAnchor: .udc("000"),
                addedBy: "store-error-tests",
                embeddingModelID: "test-model-v1"
            )
            let drawer = try await kit.capture(handle, frame, now: t0)

            // Build a corpus with a float-capable provider so embedFloat fires.
            let corpus = try await attachedCorpus(
                kit, handle, models: [.lsa(provider: HashFloatProvider(modelID: "test-miniLM-v1"))])
            try await corpus.indexContent(id: drawer.id, now: t0)
            try await kit.registerCorpus(corpus, for: handle)

            // Force the store error on the NEXT floatNearest call (single-use seam).
            await corpus._testForceFloatStoreError(
                CorpusKitError.storeUnavailable("forced-store-error-for-glk-chain-test")
            )

            let request = GLKRecallRequest(
                frame: RecallFrame(
                    filterChain: [.unconfirmed],
                    hydrationLevel: .structured,
                    ordering: .byEventTimeDesc
                ),
                mode: .unionBest,
                scoring: .rrf,
                limit: 5,
                fallback: .failClosed,
                queryText: "photosynthesis recall store error chain",
                origin: .internal
            )
            let result = try await kit.recall(handle, request)

            // [1] denseLaneStatus carries the expected dark reason.
            #expect(result.denseLaneStatus == "dark:storeError",
                "forced storeError must produce dark:storeError; got '\(result.denseLaneStatus ?? "nil")'")

            // [2] Query survived — at least one hit from other lanes.
            #expect(!result.hits.isEmpty,
                "query must survive storeError and return hits from locus/BM25/Hamming lanes")

            // [3] No fake .vectorDense evidence on any hit: the lane proposed
            // nothing. The `dense` column may still carry a value, because the
            // back-fill reads every row's stored whole-record vector and scores
            // it against the query independently of the lane's search (a column
            // is measured for every row).
            for hit in result.hits {
                #expect(!hit.sources.contains(.vectorDense),
                    "hit \(hit.id) must NOT carry vectorDense evidence after storeError; sources: \(hit.sources)")
            }

            // [4] COUNTERS — the dark counter at GLK and the store-error counter
            // at CorpusKit both emit (status + counter + no fake evidence).
            #expect(sink.count(name: "glk.recall.dense_lane_dark") >= 1,
                "glk.recall.dense_lane_dark must emit on storeError")
            #expect(sink.count(name: "corpus.float_lane.store_error") >= 1,
                "corpus.float_lane.store_error must emit on forced store error")
        }
    }
}

/// The wing-lexicon settle loop over one wing with four admitted drawers: the
/// single batch rebuilds the wing, and the debt it reports afterwards is 0,
/// so the loop stops after one paid batch. A count that stays at 1 after the
/// rebuild is the locomo drain's "1 paid, 10 remaining" line.
@Suite("Wing-lexicon settle accounting")
struct WingLexiconSettleAccountingTests {
    @Test("the settle loop's remaining debt drops to zero after the wing is rebuilt")
    func remainingDebtDropsAfterRebuild() async throws {
        let kit = GeniusLocusKit()
        let owner = OwnerCredentials(ownerIdentifier: "lexicon-settle-owner")
        let storage = InMemoryStorage(configuration: EstateConfiguration(estateID: UUID(), backend: .inMemory))
        _ = try await LocusKit.Estate.create(storage: storage, owner: owner)
        let handle = try await kit.open(storage: storage, owner: owner)
        let corpus = try await attachedCorpus(kit, handle, models: [.deterministic])
        try await storage.migrate(to: WingLexiconStore.payloadSchemaDeclaration)
        try await kit.registerCorpus(corpus, for: handle)
        for text in ["the api timeout is thirty seconds", "the api retries twice on timeout",
                     "grocery list apples and oranges", "the retry policy waits one second"] {
            let frame = CaptureFrame(content: text, channel: .typed, room: "lexicon-settle-tests",
                                     latticeAnchor: .udc("000"), addedBy: "lexicon-settle-tests",
                                     embeddingModelID: "test-model-v1")
            let drawer = try await kit.capture(handle, frame, now: t0)
            try await corpus.indexContent(id: drawer.id, now: t0)
        }
        let owedBefore = try await kit.dutyDebt(.wingLexicon, in: handle, now: t0)
        #expect(owedBefore == 1, "one wing with four admitted drawers is owed a lexicon")

        let reports = Reports()
        let paid = try await kit.payDutyUntilSettled(.wingLexicon, in: handle, now: t0) { report in
            reports.append(report)
        }
        let seen = reports.all
        #expect(paid == 1, "one wing is rebuilt once; got \(paid) from \(seen)")
        #expect(seen.count == 1, "one paid batch settles the wing; got \(seen)")
        #expect(seen.last?.remainingDebt == 0, "after the rebuild nothing is owed; got \(seen)")
        #expect(try await kit.dutyDebt(.wingLexicon, in: handle, now: t0) == 0)

    }

    private final class Reports: @unchecked Sendable {
        private var storage: [DutyDrainReport] = []
        private let lock = NSLock()
        func append(_ report: DutyDrainReport) { lock.lock(); storage.append(report); lock.unlock() }
        var all: [DutyDrainReport] { lock.lock(); defer { lock.unlock() }; return storage }
    }
}

/// The derived-signal lanes read the duty queue's census (DutyCensus.swift):
/// on a fresh handle the estate owes a wing lexicon, yet the status reports
/// `census pending` and 0, so the status read did not load the wing cohort
/// (a count would have said 1); after the duty queue's census the status
/// carries that count with its age. Twin of Rust
/// `derived_signal_lanes_read_the_duty_census`.
@Suite("Derived-signal census lanes")
struct DerivedSignalCensusLaneTests {
    @Test("the status reports census pending before the queue counts, and the census count after")
    func statusReadsTheCensus() async throws {
        let kit = GeniusLocusKit()
        let owner = OwnerCredentials(ownerIdentifier: "census-lane-owner")
        let storage = InMemoryStorage(configuration: EstateConfiguration(estateID: UUID(), backend: .inMemory))
        _ = try await LocusKit.Estate.create(storage: storage, owner: owner)
        let handle = try await kit.open(storage: storage, owner: owner)
        let corpus = try await attachedCorpus(kit, handle, models: [.deterministic])
        try await storage.migrate(to: WingLexiconStore.payloadSchemaDeclaration)
        try await kit.registerCorpus(corpus, for: handle)
        for text in ["the api timeout is thirty seconds", "the api retries twice on timeout",
                     "grocery list apples and oranges", "the retry policy waits one second"] {
            let frame = CaptureFrame(content: text, channel: .typed, room: "census-lane-tests",
                                     latticeAnchor: .udc("000"), addedBy: "census-lane-tests",
                                     embeddingModelID: "test-model-v1")
            let drawer = try await kit.capture(handle, frame, now: t0)
            try await corpus.indexContent(id: drawer.id, now: t0)
        }
        let lanes: [(String, DutyKind)] = [
            (DrainStatus.wingLexiconName, .wingLexicon),
            (DrainStatus.roomTopicsName, .roomTopics),
            (DrainStatus.latticeScoreName, .latticeScore),
        ]

        let fresh = try await kit.drainStatuses(handle)
        for (name, _) in lanes {
            let lane = try #require(fresh.first { $0.name == name })
            #expect(lane.pending == 0, "\(name) reads 0 before any census")
            #expect(lane.detail?.hasSuffix(", census pending") == true, "\(name): \(lane.detail ?? "nil")")
        }

        let now = Date()
        var counted: [String: Int] = [:]
        for (name, kind) in lanes {
            counted[name] = try await kit.dutyDebt(kind, in: handle, now: now)
        }
        #expect(counted[DrainStatus.wingLexiconName] == 1, "one wing with four admitted drawers is owed a lexicon")

        let after = try await kit.drainStatuses(handle)
        for (name, _) in lanes {
            let lane = try #require(after.first { $0.name == name })
            #expect(lane.pending == counted[name], "\(name) carries the census count")
            let detail = lane.detail ?? ""
            #expect(detail.hasPrefix("signal: "), "\(name): \(detail)")
            #expect(detail.range(of: #", census \d+s ago$"#, options: .regularExpression) != nil, "\(name): \(detail)")
        }
        #expect(DrainStatus.encodeSettled(after), "the derived-signal lanes never gate the encode barrier")
    }
}
