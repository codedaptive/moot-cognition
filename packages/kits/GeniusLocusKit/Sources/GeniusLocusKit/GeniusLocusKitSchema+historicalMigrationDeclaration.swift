// GeniusLocusKitSchema+historicalMigrationDeclaration.swift
//
// The runtime declaration for an old GLK capsule (composite: GeniusLocusKitSchema.swift).

import Foundation
import LocusKit
import SynapseKit
import CorpusKit
import CorpusKitProviders
import PersistenceKit

extension GeniusLocusKitSchema {

    /// Runtime declaration for an old GLK capsule after the estate's Locus
    /// opener has admitted its own schema. Historical snapshots remain frozen;
    /// registering their older Locus layout here would compete with the owner
    /// (notably the older `kg_facts` layout versus the current LocusKit one). The capsule still
    /// installs its other component tables and records the same historical GLK version.
    /// The derivation tables take their owner's current layout
    /// (`DerivationStore.schemaDeclaration`): the 1.10 → 1.11 capsule installs
    /// them at the current derivation version before the composite, so the
    /// frozen v1 `derivation_results` would compete with it the same way.
    public static func historicalMigrationDeclaration(_ historical: SchemaDeclaration) -> SchemaDeclaration {
        let locusNames = Set(LocusKitSchema.schema.tables.map(\.name))
        let derivationTables = Dictionary(uniqueKeysWithValues: DerivationStore.schemaDeclaration.tables.map { ($0.name, $0) })
        return SchemaDeclaration(kitID: historical.kitID, version: historical.version,
            tables: historical.tables.filter { !locusNames.contains($0.name) }.map { derivationTables[$0.name] ?? $0 },
            indices: historical.indices.filter { !locusNames.contains($0.table) },
            migrations: historical.migrations)
    }
}
