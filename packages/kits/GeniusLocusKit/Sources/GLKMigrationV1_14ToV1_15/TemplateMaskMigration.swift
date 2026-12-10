import Foundation
import GeniusLocusKit
import LocusKit
import PersistenceKit

/// Offline 1.14→1.15: LocusKit schema v22, `kg_facts.template_bitmap`
/// (ADR-037). Applies the LocusKit ladder; the v21 → v22 hop adds the column
/// at 0 on every existing fact, and no fact is rewritten. Re-stamps the
/// composite schema at the frozen 1.15 composite
/// (`preQualityRankEstateSchemaDeclaration`), so the Locus and derivation
/// tables keep their owners' layouts. Stamps 1.15 last, so an interrupted run
/// retries the same idempotent steps.
public enum TemplateMaskMigration {
    public enum Error: Swift.Error, Sendable {
        case unsupportedFormat(EstateFormatVersion?)
    }

    public static func run(storage: any Storage, now: Date) async throws {
        let format = EstateFormatStore(storage: storage)
        let found = try await format.readIfPresent()
        if found == .v1_15 { return }
        guard found == .v1_14 else { throw Error.unsupportedFormat(found) }
        try await storage.migrate(to: LocusKitSchema.schema)
        try await storage.migrate(to: GeniusLocusKitSchema.historicalMigrationDeclaration(
            GeniusLocusKitSchema.preQualityRankEstateSchemaDeclaration))
        try await format.stamp(.v1_15, now: now)
    }
}
