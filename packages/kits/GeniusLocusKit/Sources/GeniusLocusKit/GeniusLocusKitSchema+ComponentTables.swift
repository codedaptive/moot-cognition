// GeniusLocusKitSchema+ComponentTables.swift
//
// The component table lists the composites are built from (composite: GeniusLocusKitSchema.swift).

import Foundation
import LocusKit
import SynapseKit
import CorpusKit
import CorpusKitProviders
import PersistenceKit

extension GeniusLocusKitSchema {

    // MARK: - Component table lists

    /// The LocusKit tables, extracted from `LocusKitSchema.schema`.
    ///
    /// Derived rather than copied, so a LocusKit table addition reaches the
    /// GLK composite without a second edit here.
    static var locusKitTables: [TableDeclaration] {
        LocusKitSchema.schema.tables
    }

    static var locusKitIndices: [IndexDeclaration] {
        LocusKitSchema.schema.indices
    }

    /// The SynapseKit vector table, extracted from `VectorStore.schemaDeclaration`.
    static var vectorKitTables: [TableDeclaration] {
        VectorStore.schemaDeclaration.tables
    }

    static var vectorKitIndices: [IndexDeclaration] {
        VectorStore.schemaDeclaration.indices
    }

    /// The CorpusKit ATTACHED-profile tables (derived state only, keyed by
    /// Drawer ID): iix_termfreqs, iix_doclens, corpus_provider_basis,
    /// corpus_provider_counts, corpus_index_state. The declaration is live —
    /// the profile self-corrects the composite.
    static var corpusKitTables: [TableDeclaration] {
        CorpusSchemaProfile.attachedDeclaration.tables
    }

    static var corpusKitIndices: [IndexDeclaration] {
        CorpusSchemaProfile.attachedDeclaration.indices
    }

    /// The SynapseKit representation-consumer ledger (`vector_rep_claims`) —
    /// ownership state the scoped lifecycle paths consult; hydrate/flush
    /// must carry it with the vectors it describes.
    static var claimsTables: [TableDeclaration] {
        VectorRepresentationClaims.schemaDeclaration.tables
    }

    static var claimsIndices: [IndexDeclaration] {
        VectorRepresentationClaims.schemaDeclaration.indices
    }

    /// The GLK grant authorization table. Grant issuance and revocation state is
    /// security-sensitive estate state, so hydrate/flush must snapshot it with
    /// drawers, vectors, and corpus rows.
    static var grantsTables: [TableDeclaration] {
        [GrantStore.grantsTable]
    }

    /// Composite addend for GLK-owned grant authorization state.
    static let grantsSchemaVersion = 1

    /// The matrix record tables table from MatrixRecordStore.
    ///
    /// Including this table in the composite schema ensures StorageReplicator.hydrate
    /// copies persisted matrix calibration snapshots from the durable SQLite backend
    /// into the in-memory backend. Without it, hydrated estates silently cold-rebuild
    /// their matrix tier, discarding calibration curves and decay timestamps.
    ///
    /// The table is created by MatrixRecordStore in rebuildDerivedAccelerators —
    /// this composite reference does NOT transfer schema ownership; it only ensures
    /// the replication path includes the table.
    static var matrixRecordsTables: [TableDeclaration] {
        MatrixRecordStore.schemaDeclaration.tables
    }

    /// Composite addend for the GLK matrix snapshot table.
    static let matrixRecordsSchemaVersion = MatrixRecordStore.schemaDeclaration.version

}
