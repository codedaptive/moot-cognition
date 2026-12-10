import CorpusKitProviders
import Foundation
import GeniusLocusKit
import PersistenceKit

/// Offline 1.11 to 1.12 PPMI schema transition. Historical source text and
/// old provider generations are not copied; the resident builds a wing's
/// first lexicon from its current Locus cohort after the format is admitted.
public enum WingLexiconMigration {
    public enum Error: Swift.Error, Sendable {
        case unsupportedFormat(EstateFormatVersion?)
        case incompleteSchema
    }

    public static func run(storage: any Storage, now: Date) async throws {
        let format = EstateFormatStore(storage: storage)
        let found = try await format.readIfPresent()
        if found == .v1_12 { return }
        guard found == .v1_11 else { throw Error.unsupportedFormat(found) }

        // PersistenceKit's elevator owns both physical table and composite
        // signature changes. The stamp follows successful ledger and table
        // validation so an interrupted run remains retryable.
        let payload = WingLexiconStore.payloadSchemaDeclaration
        try await storage.migrate(to: payload)
        try await storage.migrate(to: GeniusLocusKitSchema.historicalMigrationDeclaration(
            GeniusLocusKitSchema.preP11EstateSchemaDeclaration))
        guard try await storage.currentSchemaVersion(for: payload.kitID) >= payload.version else {
            throw Error.incompleteSchema
        }
        _ = try await storage.rowStore.count(table: "corpus_wing_lexicon_payload", where: nil)
        try await format.stamp(.v1_12, now: now)
    }
}
