// Gate for the scoped-recall recipe (COGNITIONKIT_SPEC § 4.8, Scoped recall).
//
// First fixture: four drawers share the question's words. One carries the
// cue, one is tunnelled to it, one is the source of a fact the cue reaches
// by BM25 (no encoder, so the fact-vector read seeds nothing). The recipe
// must return exactly those three, tagged by how each entered the scope,
// and nothing from outside the neighbourhood however well it matches the
// question.
//
// Second fixture: a memory shares no word with the cue, is no fact's
// source and has no tunnel; it enters the scope only because
// `memoriesForFacts` finds it stating a seed fact, and comes back tagged
// `fact-match`. The Rust twins are in `rust/tests/scoped_recall/`:
// `cue_neighbourhood.rs` (first fixture) and `seed_fact_memories.rs` (second).
// Over 150 lines: one suite's tests; the small-files rule starts a new test file past 300 lines.

import Testing
import Foundation
import CorpusKit
import EngramLib
import LocusKit
import PersistenceKit
import PersistenceKitInMemory
import SubstrateTypes
@testable import SynapseKit
@testable import CognitionKit
@testable import GeniusLocusKit

/// Fixed index and capture-order anchor; offsets preserve each fixture's filing order.
private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

/// Zero-vector provider: the lexical lanes are the signal under test.
private struct FlatProvider: EmbeddingProvider, @unchecked Sendable {
    let modelID = "flat-v1"
    let modelVersion = "1.0.0"
    func embed(_ text: String) async throws -> Engram { Engram.zero }
    func embedFloat(_ text: String) async throws -> [Float] { [Float](repeating: 0, count: 384) }
}

@Suite("Scoped recall")
struct ScopedRecallTests {
    @Test("the question is searched only inside the cue's neighbourhood")
    func questionSearchedInsideCueNeighbourhood() async throws {
        let handle = makeTestHandle()
        let reads = RecipeEstateReadsFake()
        let hit = makeTestDrawer(id: "hit", content: "Bruno Petrov said the aunt email address is aunt@example.com", filedAt: t0)
        let neighbour = makeTestDrawer(id: "neighbour", content: "the aunt email address changed to aunt.new@example.com", filedAt: t0.addingTimeInterval(1))
        let outsider = makeTestDrawer(id: "outsider", content: "aunt email address aunt email address aunt email address", filedAt: t0.addingTimeInterval(2))
        let factSource = makeTestDrawer(id: "fact-source", content: "her aunt email address is listed as aunt.card@example.com", filedAt: t0.addingTimeInterval(3))
        await reads.scriptFactsNearest { _, _, _ in [] }
        await reads.scriptFactsMatchingText { _, text, _ in
            text == "Bruno Petrov" ? [FactLexicalMatch(factID: "fact", sourceDrawerID: factSource.id, score: 1)] : []
        }
        await reads.scriptMemoriesForFacts { _, _, _ in [:] }
        await reads.scriptActiveTunnels { _, _, _, _ in makeTestTunnels([(hit.id, neighbour.id)], wing: "w") }
        await reads.scriptResolveNodeNames { _, _ in [:] }
        await reads.scriptRecallRequest { _, request in
            if request.queryText == "Bruno Petrov" {
                return makeRecallResult(request: request, hits: fakeHydrated([hit], request.frame.hydrationLevel).map { makeRecallHit($0) })
            }
            if request.queryText == "zzqx nonexistent" {
                return makeRecallResult(request: request, hits: [])
            }
            guard request.queryText == "aunt email address",
                  let scope = request.frame.filterChain.compactMap({ filter -> Set<String>? in
                      if case .idIn(let ids) = filter { return ids }
                      return nil
                  }).first else { throw FakeUnscripted(verb: "scoped search") }
            return makeRecallResult(request: request, hits: fakeHydrated([outsider, hit, neighbour, factSource], request.frame.hydrationLevel)
                .filter { scope.contains($0.id) }.map { makeRecallHit($0) })
        }

        let matches = try await ScopedRecall.run(
            reads: reads, handle: handle, cue: "Bruno Petrov", query: "aunt email address",
            filter: .unconfirmed, wing: "", limit: 10)
        let ids = Set(matches.map(\.id))
        #expect(ids == [hit.id, neighbour.id, factSource.id],
                "the scope is the cue hit, its tunnelled neighbour and the source of the cue's fact")
        #expect(!ids.contains(outsider.id), "the best-matching outsider never enters the scope")
        let byID = Dictionary(uniqueKeysWithValues: matches.map { ($0.id, $0) })
        #expect(byID[hit.id]?.source == "hit")
        #expect(byID[neighbour.id]?.source == "tunnel")
        #expect(byID[factSource.id]?.source == "fact")
        #expect(matches.allSatisfy { !$0.content.isEmpty }, "matches carry their bodies")

        // A cue that finds neither a hit nor a fact yields an empty result,
        // not the estate.
        let none = try await ScopedRecall.run(
            reads: reads, handle: handle, cue: "zzqx nonexistent", query: "aunt email address",
            filter: .unconfirmed, wing: "", limit: 10)
        #expect(none.isEmpty)
    }

    @Test("a person's whole tunnelled history joins the scope")
    func wholeTunnelledHistoryJoinsTheScope() async throws {
        let handle = makeTestHandle()
        let reads = RecipeEstateReadsFake()
        let profile = makeTestDrawer(id: "profile", content: "Profile of Kanoa Manu, user 00", filedAt: t0)
        let children = (0..<513).map { i in
            makeTestDrawer(id: "child-\(i)", content: i == 512
                ? "we hosted a board game night with friends"
                : "exchange \(i) about the weather and work", filedAt: t0.addingTimeInterval(Double(i + 1)))
        }
        let answer: LocusKit.Drawer? = children[512]
        let outsider = makeTestDrawer(id: "outsider", content: "board game night with friends, board game night")
        let tunnels = children.enumerated().map { i, child in
            Tunnel(id: "tunnel-\(i)", sourceWing: "w", sourceRoom: "r", sourceDrawerId: child.id,
                   targetWing: "w", targetRoom: "r", targetDrawerId: profile.id, label: "parent",
                   kind: .parent, addedBy: "scoped-recall-tests", filedAt: t0.addingTimeInterval(Double(i + 1)))
        }
        await reads.scriptFactsNearest { _, _, _ in [] }
        await reads.scriptFactsMatchingText { _, _, _ in [] }
        await reads.scriptMemoriesForFacts { _, _, _ in [:] }
        await reads.scriptActiveTunnels { _, _, _, _ in tunnels }
        await reads.scriptResolveNodeNames { _, _ in [:] }
        await reads.scriptRecallRequest { _, request in
            if request.queryText == "Kanoa Manu" {
                return makeRecallResult(request: request, hits: fakeHydrated([profile], request.frame.hydrationLevel).map { makeRecallHit($0) })
            }
            guard request.queryText == "board game night with friends",
                  let scope = request.frame.filterChain.compactMap({ filter -> Set<String>? in
                      if case .idIn(let ids) = filter { return ids }
                      return nil
                  }).first else { throw FakeUnscripted(verb: "scoped search") }
            let hits = fakeHydrated([children[512], outsider], request.frame.hydrationLevel)
                .filter { scope.contains($0.id) }.map { makeRecallHit($0) }
            return makeRecallResult(request: request, hits: hits)
        }

        let matches = try await ScopedRecall.run(
            reads: reads, handle: handle, cue: "Kanoa Manu", query: "board game night with friends",
            filter: .unconfirmed, wing: "", limit: 10)
        let ids = matches.map(\.id)
        #expect(ids.first == answer?.id, "the person's own exchange is found inside their whole history")
        #expect(!ids.contains(outsider.id), "another person's history never enters the scope")
    }

    /// Deterministic 4-dim span encoder. Each keyword family owns an axis
    /// (`kayak` 0, `bruno`/`petrov` 2, `email` 3); a text with none of them
    /// points along axis 1. The vector is L2-normalised, as a real encoder's
    /// is: unnormalised, the cue hit [0, 0, 1, 1] would score 1.0 against
    /// the fact's subject half, tying the target's 1.0 against the body
    /// half, and the tie would fall to the random drawer ids. The window is
    /// wider than any fixture text, so every drawer is exactly one span.
    private struct KeywordEncoder: SpanEncoder {
        let spec = EncoderModelSpec(
            modelID: "stub-scoped-encoder-w64", modelVersion: "v1", dim: 4,
            queryPrefix: "", docPrefix: "", pooling: .mean, tokenizerHash: "stub",
            windowWords: 64, overlapDivisor: 2, maxSpans: 4, maxSequence: 256)
        static func vector(_ text: String) -> [Float] {
            let t = text.lowercased()
            var v: [Float] = [0, 0, 0, 0]
            if t.contains("kayak") { v[0] = 1 }
            if t.contains("bruno") || t.contains("petrov") { v[2] = 1 }
            if t.contains("email") { v[3] = 1 }
            if v == [0, 0, 0, 0] { v[1] = 1 }
            let norm = v.reduce(0) { $0 + $1 * $1 }.squareRoot()
            return v.map { $0 / norm }
        }
        func encodeQuery(_ text: String) async throws -> [Float] { Self.vector(text) }
        func encodeSpans(_ spans: [String]) async throws -> [[Float]] { spans.map(Self.vector) }
    }

    // slow: end-to-end product validation (live estate, FDC build)
    @Test("a memory stating a seed fact enters the scope only through memoriesForFacts, tagged fact-match")
    func factMatchIsItsOwnRoute() async throws {
        let kit = GeniusLocusKit()
        let storage = InMemoryStorage(configuration: EstateConfiguration(estateID: UUID(), backend: .inMemory))
        guard case .new(let newDatabase) = try await EstateDatabaseClassifier.classify(storage: storage) else {
            Issue.record("fresh InMemory storage did not classify as new")
            return
        }
        let handle = try await kit.provision(
            newDatabase: newDatabase,
            storage: storage, owner: OwnerCredentials(ownerIdentifier: "scoped-recall-fact-match"),
            params: EstateProvisionParams(
                estateName: "Scoped Recall Fact Match Estate", kind: .glk,
                zoomWindowLow: 1, zoomWindowHigh: 10,
                frameworkProfile: "KnowledgeWork", syncMode: .none, lifetime: .ephemeral),
            embeddingModels: [.deterministic])
        defer { Task { try? await kit.close(handle) } }
        // GLK's vector lane gets its own store, so the corpus engine's zero vectors in the
        // estate storage's shared store never reach the cue recall (as Rust tests/scoped_recall/seed_fact_memories.rs does).
        let vectorStorage = InMemoryStorage(configuration: EstateConfiguration(estateID: UUID(), backend: .inMemory))
        try await vectorStorage.migrate(to: VectorStore.schemaDeclaration)
        await kit.registerVectorStore(VectorStore(storage: vectorStorage), for: handle)
        await kit.registerSpanEncoder(KeywordEncoder(), for: handle)
        let estate = try await LocusKit.Estate.open(
            storage: storage, owner: OwnerCredentials(ownerIdentifier: "scoped-recall-fact-match"),
            identityKeyStore: InMemoryEstateIdentityKeyStore())
        let corpus = try await CorpusKit.CorpusContentEngine(
            storage: storage,
            configuration: CorpusContentConfiguration(mode: .attached, indexUnit: .wholeContent),
            source: LocusDrawerCorpusContentSource(estate: estate),
            models: [.lsa(provider: FlatProvider())])

        func capture(_ content: String, now: Date) async throws -> LocusKit.Drawer {
            let frame = CaptureFrame(
                content: content, channel: .typed, room: "r",
                latticeAnchor: .udc("000"), addedBy: "scoped-recall-tests",
                embeddingModelID: "test-model-v1", wing: "w")
            let d = try await kit.capture(handle, frame, now: now)
            try await corpus.indexContent(id: d.id, now: t0)
            return d
        }
        // The cue hit, and the source of the seed fact: [0, 0, 1, 1]
        // normalised, cosine 0.707 with the fact's subject half.
        let hit = try await capture("Bruno Petrov said the aunt email address is aunt@example.com", now: t0)
        // The target: no cue word, no tunnel, no fact names it as source.
        // It says what the fact's body says: [1, 0, 0, 0], cosine 1 with the
        // body half, so it is the fact's best memory.
        let target = try await capture("the red paddle kayak rests in the boathouse by the lake", now: t0.addingTimeInterval(1))
        // An outsider: [0, 1, 0, 0], cosine 0 with both halves.
        let outsider = try await capture("grocery list with milk bread and eggs for saturday", now: t0.addingTimeInterval(2))
        // The seed fact: subject half "Bruno Petrov" [0, 0, 1, 0], body half
        // "keeps a kayak" [1, 0, 0, 0]. Filed with the encoder registered, so
        // its two rows are written inline.
        let fact = try await kit.captureKGFact(
            handle, subject: "Bruno Petrov", predicate: "keeps", object: "a kayak",
            sourceDrawerID: hit.id, addedBy: "scoped-recall-tests", now: t0)
        // Pay the drawers' span debt so memoriesForFact can read them.
        var batches = 0
        while batches < 8, try await kit.runSpanEncodeBatch(handle: handle, now: t0) > 0 { batches += 1 }
        #expect(batches < 8, "the span debt drains")
        try await kit.registerCorpus(corpus, for: handle)

        // The only route is the fact match. The target is not a cue hit ...
        let cueHits = try await kit.recall(handle, GLKRecallRequest(
            frame: LocusKit.RecallFrame(
                filterChain: [.unconfirmed], hydrationLevel: .bitmapOnly,
                limit: ScopedRecall.defaultScopeHits, ordering: .byEventTimeDesc),
            mode: .corpusOnly, scoring: .raw, limit: ScopedRecall.defaultScopeHits,
            fallback: .allowDegraded, queryText: "Bruno Petrov", origin: .internal,
            subSpanScoring: .off))
        let cueHitIDs = Set(cueHits.hits.map(\.id))
        #expect(cueHitIDs.contains(hit.id))
        #expect(!cueHitIDs.contains(target.id), "the target shares no word with the cue")
        // ... is no seed fact's source ...
        let seeds = try await kit.factsNearest(handle, probe: .text("Bruno Petrov"), limit: 10).map(\.sourceDrawerID)
            + (try await kit.factsMatchingText(handle, text: "Bruno Petrov", limit: 10)).map(\.sourceDrawerID)
        #expect(!seeds.isEmpty && seeds.allSatisfy { $0 == hit.id })
        // ... and has no tunnel.
        #expect(try await kit.activeTunnels(in: handle, from: target.id).isEmpty)
        #expect(try await kit.activeTunnels(in: handle, to: target.id).isEmpty)
        // memoriesForFact names it first.
        let stated = try await kit.memoriesForFact(handle, factID: fact.id, limit: 1)
        #expect(stated.map(\.drawerID) == [target.id])

        let matches = try await ScopedRecall.run(
            kit: kit, handle: handle, cue: "Bruno Petrov", query: "where is the kayak kept by the lake",
            filter: .unconfirmed, wing: "", limit: 10, factMatches: 1)
        let byID = Dictionary(uniqueKeysWithValues: matches.map { ($0.id, $0) })
        #expect(byID[target.id]?.source == "fact-match", "the target enters only through memoriesForFacts")
        #expect(byID[hit.id]?.source == "hit", "a cue hit keeps its first route though it is also the fact's source")
        #expect(byID[outsider.id] == nil, "the outsider is not the fact's best memory and never enters")
    }
}
