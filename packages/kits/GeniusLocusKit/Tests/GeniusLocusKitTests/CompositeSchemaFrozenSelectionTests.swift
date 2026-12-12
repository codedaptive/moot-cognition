// CompositeSchemaFrozenSelectionTests.swift
//
// The frozen composite a stored ledger version selects, and the versions the
// frozen composites shipped with. Rust twins pair by name.

import Testing
import PersistenceKit
@testable import GeniusLocusKit

struct CompositeSchemaFrozenSelectionTests {

    enum FrozenLayout: String, CaseIterable, Sendable {
        case preP03, preP06, preP11, preP14, preTemplateMask, preQualityRank, current

        var declaration: SchemaDeclaration {
            switch self {
            case .preP03: GeniusLocusKitSchema.preP03EstateSchemaDeclaration
            case .preP06: GeniusLocusKitSchema.preP06EstateSchemaDeclaration
            case .preP11: GeniusLocusKitSchema.preP11EstateSchemaDeclaration
            case .preP14: GeniusLocusKitSchema.preP14EstateSchemaDeclaration
            case .preTemplateMask: GeniusLocusKitSchema.preTemplateMaskEstateSchemaDeclaration
            case .preQualityRank: GeniusLocusKitSchema.preQualityRankEstateSchemaDeclaration
            case .current: GeniusLocusKitSchema.estateSchemaDeclaration
            }
        }
    }

    private static func columns(_ table: String, in schema: SchemaDeclaration) -> [String] {
        schema.tables.first { $0.name == table }?.columns.map(\.name) ?? []
    }

    @Test(arguments: FrozenLayout.allCases)
    func frozenSelectionPicksEachLayout(_ layout: FrozenLayout) {
        let expected = layout.declaration
        let picked = GeniusLocusKitSchema.frozenEstateSchemaDeclaration(storedVersion: expected.version)
        #expect(picked.version == expected.version)
        #expect(picked.layoutSignatureText() == expected.layoutSignatureText())
        switch layout {
        case .preQualityRank:
            #expect(Self.columns("kg_facts", in: picked).contains("template_bitmap"))
            #expect(!Self.columns("derivation_results", in: picked).contains("quality_rank"))
        case .preTemplateMask:
            #expect(!Self.columns("kg_facts", in: picked).contains("template_bitmap"))
        case .preP14:
            #expect(!Self.columns("kg_facts", in: picked).contains("derivation_result_id"))
            #expect(!picked.tables.contains { ["model_provider_registrations", "derivation_work_claims"].contains($0.name) })
        default:
            break
        }
    }

    /// Component versions as declared: VectorStore 7, VectorRepresentationClaims 1,
    /// CorpusKit attached 15 (index state 4 + coverage 1 + configuration 1 +
    /// inverted index 1 + basis 4 + provider counts 4), EstateFormatStore 1,
    /// grants 1, matrix records 2, FactDerivationBindingStore 1,
    /// WingLexiconStore 1, FactCanonicalValueStore 1, PreferredWorkerStore 1.
    ///
    /// 1.15 (LocusKit 22, GeniusLocusKitDerivations 1):
    ///   22 + 7 + 1 + 15 + 1 + 1 + 2 + 1 + 1 + 1 + 1 + 1 = 54
    /// 1.14 (LocusKit 21, GeniusLocusKitDerivations 1): 54 - 1 = 53
    /// 1.13 (LocusKit 20, GeniusLocusKitDerivations 1, no PreferredWorkerStore):
    ///   53 - 1 - 1 = 51
    @Test func historicalThresholdsHoldAtShippedValues() {
        #expect(GeniusLocusKitSchema.preQualityRankEstateSchemaDeclaration.version == 54)
        #expect(GeniusLocusKitSchema.preTemplateMaskEstateSchemaDeclaration.version == 53)
        #expect(GeniusLocusKitSchema.preP14EstateSchemaDeclaration.version == 51)
    }
}
