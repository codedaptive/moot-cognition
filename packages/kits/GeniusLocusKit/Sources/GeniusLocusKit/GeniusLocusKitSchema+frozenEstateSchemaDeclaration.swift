// GeniusLocusKitSchema+frozenEstateSchemaDeclaration.swift
//
// `frozenEstateSchemaDeclaration(storedVersion:)`: the composite a frozen estate opens with (composite: GeniusLocusKitSchema.swift).

import Foundation
import PersistenceKit

extension GeniusLocusKitSchema {

    /// The historical composite for a frozen estate's stored GeniusLocusKit
    /// ledger version. `openExisting` requires the ledger version to equal the
    /// declaration's, so each frozen layout keeps the version it shipped with:
    /// below preP06 → preP03; below preP11 → preP06 (1.11); below preP14 →
    /// preP11 (1.12); below preTemplateMask → preP14 (1.13); below
    /// preQualityRank → preTemplateMask (1.14); below the current version →
    /// preQualityRank (1.15); otherwise the current one.
    static func frozenEstateSchemaDeclaration(storedVersion stored: Int) -> SchemaDeclaration {
        let preTemplateMask = preTemplateMaskEstateSchemaDeclaration
        let preQualityRank = preQualityRankEstateSchemaDeclaration
        if stored < preP06EstateSchemaDeclaration.version { return preP03EstateSchemaDeclaration }
        if stored < preP11EstateSchemaDeclaration.version { return preP06EstateSchemaDeclaration }
        if stored < preP14EstateSchemaDeclaration.version { return preP11EstateSchemaDeclaration }
        if stored < preTemplateMask.version { return preP14EstateSchemaDeclaration }
        if stored < preQualityRank.version { return preTemplateMask }
        if stored < version { return preQualityRank }
        return estateSchemaDeclaration
    }
}
