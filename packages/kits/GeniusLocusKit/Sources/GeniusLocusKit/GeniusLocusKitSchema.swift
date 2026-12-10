// GeniusLocusKitSchema.swift
//
// The explicit composite SchemaDeclaration for a GLK estate.
//
// A GeniusLocus estate is a composition of three kits plus GLK-owned tables:
//
//   LocusKit      — drawers, tunnels, diary, manifest, kg_facts, proposals,
//                   associations, learned_references, source_catalog,
//                   node_bundles, container_fingerprints, recall_trace, keys,
//                   snapshot_registry, snapshot_attestations
//   SynapseKit     — vectors (+ the vector_rep_claims consumer ledger)
//   CorpusKit     — the ATTACHED derived profile only: iix_termfreqs,
//                   iix_doclens, corpus_provider_basis,
//                   corpus_provider_counts, corpus_index_state.
//                   NO canonical content table — LocusKit Drawers are the
//                   one content home.
//   GLK grants    — grants
//   GLK matrix    — matrix record tables
//
// The authoritative table list is the LIVE component declarations composed
// below — never a count or version copied into prose. `CompositeSchemaSignatureTests`
// freezes the derived layout signature cross-port. The PersistenceKit-internal tables
// (_storagekit_audit, _storagekit_migrations, _storagekit_blobs,
// _storagekit_vector_meta) are NOT declared here — they are created
// unconditionally by the backend on every open.
//
// This declaration is the input to `StorageReplicator.hydrate` and
// `StorageReplicator.flush`. The replication primitive iterates
// `schema.tables` for the row-snapshot path and requires an explicit,
// correct table list to copy the full estate state. Without this
// declaration the caller would have to assemble it ad-hoc; providing
// it here avoids drift between what is opened and what is replicated.
//
// IMPORTANT: matrix record tables MUST be in this composite so StorageReplicator.hydrate
// copies it from the durable SQLite backend into the in-memory backend before
// rebuildDerivedAccelerators runs. Without it, hydrated estates always cold-rebuild
// the matrix tier, discarding persisted calibration state.
//
// Kit ID and version: the composite uses "GeniusLocusKit" as the kit
// identifier and the sum of the LIVE component declaration versions plus
// the GLK-owned addends — never a hand-copied number. (BasisStore is the
// separate "CorpusKitBasis" kit-ID schema, not part of this composite,
// so its version is not summed here.)
// The schema gate in the replication primitive checks this version on
// both the source and destination; both must be opened with this same
// declaration before a flush or hydrate.
//
// Reference: GENIUSLOCUSKIT_SPEC I-16 (composite schema and replication gate).
//
// The frozen and per-kit declarations and the component table lists sit in
// GeniusLocusKitSchema+*.swift beside this file.

import Foundation
import LocusKit
import SynapseKit
import CorpusKit
import CorpusKitProviders
import PersistenceKit

public enum GeniusLocusKitSchema {

    /// The kit identifier recorded in PersistenceKit's migrations table for
    /// the composite GLK estate schema. Distinct from "LocusKit", "SynapseKit",
    /// and "CorpusKit" so the schema gate distinguishes a GLK-level open from
    /// a single-kit open against the same database.
    public static let kitID = "GeniusLocusKit"

    /// Composite schema version. Defined as the sum of the LIVE component
    /// declaration versions plus the GLK-owned addends — deliberately not
    /// restated as a number here (a copied literal goes stale; the live sum
    /// cannot). Component declarations are live references so a component
    /// bump self-corrects the composite without a hand-edited constant.
    /// (BasisStore is the separate "CorpusKitBasis" kit-ID schema, not part
    /// of this composite, so it is not summed.) Migration detection keys on
    /// schema declarations plus layout signatures, never on one magic
    /// version number.
    public static let version =
        LocusKitSchema.version
        + VectorStore.schemaDeclaration.version
        + VectorRepresentationClaims.schemaDeclaration.version
        + CorpusSchemaProfile.attachedDeclaration.version
        + EstateFormatStore.schemaDeclaration.version
        + grantsSchemaVersion
        + matrixRecordsSchemaVersion
        + DerivationStore.schemaDeclaration.version
        + FactDerivationBindingStore.schemaDeclaration.version
        + WingLexiconStore.payloadSchemaDeclaration.version
        + FactCanonicalValueStore.schemaDeclaration.version
        + PreferredWorkerStore.schemaDeclaration.version

    /// The complete composite schema declaration for a GeniusLocus estate.
    ///
    /// Compose the component kit tables and indices into a single declaration
    /// under the "GeniusLocusKit" kit ID and composite version. The caller passes
    /// this to:
    ///   - `Storage.open(schema:)` — creates every declared table, index, and
    ///     generated-column triggers in the target backend.
    ///   - `StorageReplicator.flush(from:into:schema:)` — replicates every declared table plus audit events into the durable backend.
    ///   - `StorageReplicator.hydrate(into:from:schema:)` — replicates every declared table plus audit events from the durable backend into a fresh in-memory backend before `Estate.open` runs against it.
    ///
    /// The matrix record tables table is included here so hydration copies
    /// persisted matrix calibration state into the in-memory backend.
    /// Without it, rebuildDerivedAccelerators always cold-rebuilds the
    /// matrix tier, discarding saved calibration curves and timestamps.
    public static var estateSchemaDeclaration: SchemaDeclaration {
        SchemaDeclaration(
            kitID: kitID,
            version: version,
            tables: locusKitTables + vectorKitTables + claimsTables + corpusKitTables + EstateFormatStore.schemaDeclaration.tables + grantsTables + matrixRecordsTables
                + DerivationStore.schemaDeclaration.tables + FactDerivationBindingStore.schemaDeclaration.tables
                + WingLexiconStore.payloadSchemaDeclaration.tables
                + FactCanonicalValueStore.schemaDeclaration.tables
                + PreferredWorkerStore.schemaDeclaration.tables,
            indices: locusKitIndices + vectorKitIndices + claimsIndices + corpusKitIndices
                + MatrixRecordStore.schemaDeclaration.indices
                + DerivationStore.schemaDeclaration.indices + FactDerivationBindingStore.schemaDeclaration.indices
                + WingLexiconStore.payloadSchemaDeclaration.indices
                + FactCanonicalValueStore.schemaDeclaration.indices
                + PreferredWorkerStore.schemaDeclaration.indices
        )
    }
}
