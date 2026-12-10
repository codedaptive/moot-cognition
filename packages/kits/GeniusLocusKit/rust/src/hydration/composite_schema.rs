// hydration/composite_schema.rs — the live composite GLK SchemaDeclaration: every component
// kit's tables plus the GLK-owned grants and matrix record tables.

use persistence_kit::schema::SchemaDeclaration;
use crate::grants::GrantStore;
use crate::matrix::MatrixRecordStore;
/// The explicit composite SchemaDeclaration for a GeniusLocus estate.
///
/// A GeniusLocus estate is a composition of the LocusKit, SynapseKit and
/// CorpusKit declarations plus GLK-owned tables.
/// The composite schema aggregates all user-visible tables and uses the SUM of
/// the ten component declaration versions plus two GLK-owned addends:
///   +1 grants                 — security-sensitive estate authorization state
///   + MatrixRecordStore declaration version — matrix_cells, matrix tier calibration persistence
/// (BasisStore is the separate "CorpusKitBasis" kit-ID schema, not part of
/// this composite, so its version is not summed.) The version is computed
/// from the live component declarations below, so a future component bump
/// self-corrects the composite without a hand-edited literal.
///
/// IMPORTANT: matrix_cells MUST be in this composite so replication::hydrate
/// copies it from the durable SQLite backend into the in-memory backend before
/// rebuild_derived_accelerators runs. Without it, hydrated estates silently
/// cold-rebuild the matrix tier, discarding persisted calibration state.
///
/// The composite schema is opened on both source and destination storages
/// before calling `replication::hydrate` or `replication::flush` so the
/// replication gate (which checks the global current_schema_version against
/// schema.version) sees the same composite version on both sides.
///
/// # Version rationale
///
/// The Rust replication primitive checks the global schema version, not a
/// per-kit version. Opening the composite schema advances the
/// global version to max(existing, composite). Because the composite is the
/// SUM of the component versions it is always >= every component version,
/// so opening it writes exactly the composite version to the migrations table
/// without touching existing data tables (CREATE TABLE IF NOT EXISTS). For
/// fresh in-memory storages it creates all component tables plus the GLK-owned
/// tables at once.
pub fn composite_schema() -> SchemaDeclaration {
    let lk = locus_kit::schema::schema();
    let vk = synapsekit::VectorStore::schema_declaration();
    // The composite carries the CorpusKit ATTACHED profile (derived state
    // only, Drawer-ID keyed) plus the SynapseKit representation-claims ledger,
    // and no canonical content table.
    let ck = corpus_kit::attached_declaration();
    let claims = synapsekit::VectorRepresentationClaims::schema_declaration();
    let estate_format = crate::estate_format::EstateFormatStore::schema_declaration();
    let derivations = crate::derivations::DerivationStore::schema_declaration();
    let fact_bindings = locus_kit::fact_derivation_binding::FactDerivationBindingStore::schema_declaration();
    let wing_lexicon = corpus_kit_providers::wing_lexicon_store::WingLexiconStore::payload_schema_declaration();
    let canonical_facts = locus_kit::fact_enumeration::FactCanonicalValueStore::schema_declaration();
    let workers = crate::preferred_worker::PreferredWorkerStore::schema_declaration();

    // Composite version = sum of the ten component declaration versions
    // (LocusKit, SynapseKit vectors and claims, CorpusKit attached, estate format,
    // derivations, fact bindings, wing lexicon, canonical facts, preferred workers)
    // plus two GLK-owned addends:
    //   +1 grants                 — security-sensitive estate authorization state
    //   + MatrixRecordStore version — matrix_cells, matrix tier calibration persistence
    //
    // The matrix record tables, including matrix_cells, MUST stay in this
    // composite so replication::hydrate copies them from durable into in_memory.
    // Swift hydrate loads the persisted generation at open. Rust open_hydrating
    // full-rebuilds at open; the first subsequent matrix refresh
    // (MatrixRefreshWorker via request_matrix_refresh) loads the copied persisted
    // generation and folds forward, or fully rebuilds when none exists. Omitting
    // these tables discards persisted calibration state in both ports.
    //
    // The live sum, never a copied number, so the value cannot go stale.
    let grants_schema_version = 1;
    let matrix_records_schema_version = MatrixRecordStore::schema_declaration().version;
    let composite_version = lk.version + vk.version + claims.version + ck.version
        + estate_format.version
        + grants_schema_version
        + matrix_records_schema_version
        + derivations.version + fact_bindings.version + wing_lexicon.version + canonical_facts.version + workers.version;

    let mx_records = MatrixRecordStore::schema_declaration();

    let mut tables = Vec::new();
    tables.extend(lk.tables);
    tables.extend(vk.tables);
    tables.extend(claims.tables);
    tables.extend(ck.tables);
    tables.extend(estate_format.tables);
    tables.push(GrantStore::grants_table());
    // matrix_cells follows the grants table. Table order does not enter the
    // composite version, which is the sum at the top of this function.
    tables.extend(mx_records.tables);
    tables.extend(derivations.tables);
    tables.extend(fact_bindings.tables);
    tables.extend(wing_lexicon.tables);
    tables.extend(canonical_facts.tables);
    tables.extend(workers.tables);

    let mut indices = Vec::new();
    indices.extend(lk.indices);
    indices.extend(vk.indices);
    indices.extend(claims.indices);
    indices.extend(ck.indices);
    indices.extend(derivations.indices);
    indices.extend(fact_bindings.indices);
    indices.extend(wing_lexicon.indices);
    indices.extend(canonical_facts.indices);
    indices.extend(workers.indices);

    SchemaDeclaration {
        kit_id: "GeniusLocusKit".to_string(),
        // The live sum computed above — deliberately not restated as a
        // number (a copied literal goes stale; the live sum cannot). The
        // layout signature is frozen by
        // composite_schema_signature_tests.rs.
        version: composite_version,
        tables,
        indices,
        // No cross-kit migrations at the composite level — each component kit
        // manages its own schema evolution. The composite version is derived
        // from the component versions above plus the two GLK-owned addends,
        // so a component bump self-corrects the composite.
        migrations: vec![],
    }
}
