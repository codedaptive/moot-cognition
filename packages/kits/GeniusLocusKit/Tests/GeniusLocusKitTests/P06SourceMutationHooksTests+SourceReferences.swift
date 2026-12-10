// P06SourceMutationHooksTests+SourceReferences.swift
// P06SourceMutationHooksTests: source references on capture, withdraw and move, PPMI rollback and the per-wing count row (suite declared in P06SourceMutationHooksTests.swift).

import CorpusKit
@_spi(Testing) import CorpusKitProviders
import Foundation
import LocusKit
import PersistenceKit
import PersistenceKitInMemory
import PersistenceKitSQLite
import SubstrateTypes
import Testing
@testable import GeniusLocusKit
import GeniusLocusKitTestSupport

extension P06SourceMutationHooksTests {
    @Test func captureWithdrawAndMoveMaintainSourceReferences() async throws {
        let kit = GeniusLocusKit()
        let owner = OwnerCredentials(ownerIdentifier: "source-hook-test")
        let storage = InMemoryStorage(configuration: EstateConfiguration(estateID: UUID(), backend: .inMemory))
        _ = try await LocusKit.Estate.create(storage: storage, owner: owner)
        let handle = try await kit.open(storage: storage, owner: owner)
        let backing = storage
        let corpus = try await attachedCorpus(kit, handle, models: [.deterministic])
        try await backing.migrate(to: WingLexiconStore.payloadSchemaDeclaration)
        try await kit.registerCorpus(corpus, for: handle)
        var drawers: [Drawer] = []
        for text in ["alpha beta gamma", "beta gamma delta", "gamma delta epsilon"] {
            drawers.append(try await kit.capture(handle, CaptureFrame(content: text, channel: .typed,
                room: "notes", latticeAnchor: .udc("100"), addedBy: "source-hook-test",
                embeddingModelID: "deterministic", wing: "First"), now: Self.captureNow.addingTimeInterval(TimeInterval(drawers.count))))
        }
        func references() async throws -> [StorageRow] {
            try await backing.rowStore.query(table: "corpus_provider_count_references", where: nil,
                orderBy: [], limit: nil, offset: nil)
        }
        let captured = try await references()
        #expect(captured.count == 3)
        let oldModel = try #require(captured.first { $0["content_id"] == .text(drawers[1].id) }?["model_id"])
        try await kit.withdraw(handle, WithdrawFrame(rowID: drawers[0].id, reason: "obsolete"))
        let withdrawn = try await references()
        #expect(withdrawn.count == 2)
        #expect(!withdrawn.contains { $0["content_id"] == .text(drawers[0].id) })
        try await kit.reanchor(handle, ReanchorFrame(rowID: drawers[1].id, toRoom: "notes", toWing: "Second"))
        let moved = try await references()
        #expect(moved.count == 2)
        let newModel = try #require(moved.first { $0["content_id"] == .text(drawers[1].id) }?["model_id"])
        #expect(newModel != oldModel)
    }

    @Test func failedSourceTransactionRollsBackPPMICounts() async throws {
        enum InjectedFailure: Error { case afterFold }
        /// Folds the transaction's captures at finish, checks they are visible
        /// in the source transaction, then fails it.
        actor FailingSession: DrawerSourceMutationSession {
            let lexicon: WingLexiconStore
            let wingID: String
            var changes: [WingLexiconChange] = []
            init(lexicon: WingLexiconStore, wingID: String) { self.lexicon = lexicon; self.wingID = wingID }
            func observe(before: StorageRow?, after: StorageRow?, rows: any RowStore, now: Date) async throws {
                guard let after, case .text(let id)? = after["id"],
                    case .text(let content)? = after["content"] else { throw InjectedFailure.afterFold }
                changes.append(WingLexiconChange(sourceID: id, previous: nil, current: WingLexiconDocument(id: id,
                    revision: 1, digest: CorpusContentDigest.digest(content), text: content,
                    rawState: 0, rawSensitivity: 0)))
            }
            func finish(rows: any RowStore, now: Date) async throws {
                try await lexicon.foldMutations(wingID: wingID, changes: changes, now: now, into: rows)
                // Both writes are visible inside this exact source transaction.
                #expect(try await rows.count(table: "drawers", where: nil) == 1)
                #expect(try await rows.count(table: "corpus_provider_count_references", where: nil) == 1)
                throw InjectedFailure.afterFold
            }
        }
        struct FailingObserver: DrawerSourceMutationObserver {
            let lexicon: WingLexiconStore
            let wingID: String
            func makeSession() -> any DrawerSourceMutationSession { FailingSession(lexicon: lexicon, wingID: wingID) }
        }
        let kit = GeniusLocusKit()
        let owner = OwnerCredentials(ownerIdentifier: "source-rollback-test")
        let storage = InMemoryStorage(configuration: EstateConfiguration(estateID: UUID(), backend: .inMemory))
        _ = try await LocusKit.Estate.create(storage: storage, owner: owner)
        let handle = try await kit.open(storage: storage, owner: owner)
        let corpus = try await attachedCorpus(kit, handle, models: [.deterministic])
        try await storage.migrate(to: WingLexiconStore.payloadSchemaDeclaration)
        try await kit.registerCorpus(corpus, for: handle)
        let estate = try await kit.estate(for: handle)
        let installed = await estate.installSourceMutationObserver(backing: storage,
            observer: FailingObserver(lexicon: WingLexiconStore(storage: storage), wingID: UUID().uuidString.lowercased()))
        #expect(installed)
        await #expect(throws: (any Error).self) {
            _ = try await kit.capture(handle, CaptureFrame(content: "alpha beta gamma", channel: .typed,
                room: "notes", latticeAnchor: .udc("100"), addedBy: "source-rollback-test",
                embeddingModelID: "deterministic", wing: "First"), now: Self.captureNow)
        }
        #expect(try await storage.rowStore.count(table: "drawers", where: nil) == 0)
        #expect(try await storage.rowStore.count(table: "corpus_provider_count_references", where: nil) == 0)
        #expect(try await storage.rowStore.count(table: "corpus_provider_counts", where: nil) == 0)
    }

    /// Cost guard (WING-LEXICON-BATCH-FOLD): N rows into each of two wings in
    /// one source transaction decode each wing's counts row exactly once.
    @Test func batchCaptureDecodesEachWingCountsRowOnce() async throws {
        let kit = GeniusLocusKit()
        let owner = OwnerCredentials(ownerIdentifier: "source-cost-guard")
        let storage = InMemoryStorage(configuration: EstateConfiguration(estateID: UUID(), backend: .inMemory))
        _ = try await LocusKit.Estate.create(storage: storage, owner: owner)
        let handle = try await kit.open(storage: storage, owner: owner)
        let corpus = try await attachedCorpus(kit, handle, models: [.deterministic])
        try await storage.migrate(to: WingLexiconStore.payloadSchemaDeclaration)
        try await kit.registerCorpus(corpus, for: handle)
        func frame(_ text: String, wing: String) -> CaptureFrame {
            CaptureFrame(content: text, channel: .typed, room: "notes", latticeAnchor: .udc("100"),
                addedBy: "source-cost-guard", embeddingModelID: "deterministic", wing: wing)
        }
        // Seed both wings so each has a counts row to decode.
        for (i, wing) in ["First", "Second"].enumerated() { _ = try await kit.capture(handle, frame("seed \(wing) anchor", wing: wing), now: Self.captureNow.addingTimeInterval(TimeInterval(i))) }
        #expect(try await storage.rowStore.count(table: "corpus_provider_counts", where: nil) == 2)
        let frames = (0..<24).map { frame("note \($0) about anchor topic \($0 % 5)", wing: $0 % 2 == 0 ? "First" : "Second") }
        let probe = WingLexiconDecodeProbe()
        try await WingLexiconDecodeProbe.$current.withValue(probe) {
            _ = try await kit.captureBatch(handle, frames, now: Self.captureNow.addingTimeInterval(2))
        }
        #expect(probe.decodes == 2, "one counts-row decode per wing, not one per row")
        #expect(try await storage.rowStore.count(table: "corpus_provider_count_references", where: nil) == 26)
    }
}
