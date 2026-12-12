// CompositeSchemaVersionTests.swift
// CompositeSchemaVersionTests: GLK composite schema version equals the sum of component versions.

import Testing
import Foundation
import SubstrateTypes
import EngramLib
import LocusKit
import SynapseKit
import CorpusKit
import CorpusKitProviders
import PersistenceKit
import PersistenceKitInMemory
import PersistenceKitSQLite
import PersistenceKitReplication
import GeniusLocusKitTestSupport
@testable import GeniusLocusKit

// MARK: - Composite schema-version conformance (nullable entity ext slots ext-slot coupling)

@Suite("GLK composite schema version == sum of component versions", .scratchDirectory)
struct CompositeSchemaVersionTests {

    /// The composite version is the sum of the LIVE component declaration
    /// versions plus the two GLK-owned addends — computed here from those
    /// declarations, never restated as a magic number (stale-literal rule,
    /// GLK shared-content 1.1 P0; the layout itself is frozen structurally
    /// by `CompositeSchemaSignatureTests`). This guards the version coupling
    /// the Rust replication gate depends on: a drift between composite and
    /// the gate's expected value would let a fresh estate open at a version
    /// the gate rejects.
    @Test("composite version includes grant and matrix_snapshot tables and equals the component sum")
    func compositeVersionEqualsComponentSum() {
        // +grants addend, +matrix_snapshot addend = two GLK-owned table addends,
        // then the five fact-derivation, wing-lexicon and preferred-worker stores.
        let componentSum =
            LocusKitSchema.version
            + VectorStore.schemaDeclaration.version
            + VectorRepresentationClaims.schemaDeclaration.version
            + CorpusSchemaProfile.attachedDeclaration.version
            + EstateFormatStore.schemaDeclaration.version
            + 1  // grants
            + MatrixRecordStore.schemaDeclaration.version
            + DerivationStore.schemaDeclaration.version
            + FactDerivationBindingStore.schemaDeclaration.version
            + WingLexiconStore.payloadSchemaDeclaration.version
            + FactCanonicalValueStore.schemaDeclaration.version
            + PreferredWorkerStore.schemaDeclaration.version
        #expect(GeniusLocusKitSchema.version == componentSum)
        // The declaration the gate actually consumes carries the same version
        // and includes grant authorization state and matrix snapshot state
        // in hydrate/flush snapshots.
        #expect(GeniusLocusKitSchema.estateSchemaDeclaration.version == componentSum)
        #expect(GeniusLocusKitSchema.estateSchemaDeclaration.tables.contains { $0.name == "grants" })
        // matrix_snapshot must be in the composite so hydration copies persisted
        // calibration state from the durable backend into the in-memory backend.
        #expect(GeniusLocusKitSchema.estateSchemaDeclaration.tables.contains { $0.name == "matrix_cells" })
    }

    /// A fresh in-memory estate opens with the composite schema and registers
    /// the composite version under the "GeniusLocusKit" kit ID — the value the
    /// replication schema gate checks.
    @Test("fresh estate opens and registers the live composite version")
    func freshEstateOpensAtCompositeVersion() async throws {
        let storage = makeInMemoryStorage()
        try await storage.open(schema: GeniusLocusKitSchema.estateSchemaDeclaration)
        let registered = try await storage.currentSchemaVersion(for: GeniusLocusKitSchema.kitID)
        #expect(registered == GeniusLocusKitSchema.version)
    }
}
