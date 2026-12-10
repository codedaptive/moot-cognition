// hydration/composite_version_tests.rs — the composite and frozen composite version sums.
use super::*;
use crate::matrix::MatrixRecordStore;

/// Swift twin: `preP11P06P03HoldAcrossLocusHopsAfterV20`.
/// Parity requires LocusKit hops after v20 not to move these frozen versions.
#[test]
fn pre_p11_p06_p03_hold_across_locus_hops_after_v20() {
    let locus = locus_kit::schema::SCHEMA_VERSION;
    let composite = composite_schema().version;
    let canonical = locus_kit::fact_enumeration::FactCanonicalValueStore::schema_declaration().version;
    let wing = corpus_kit_providers::wing_lexicon_store::WingLexiconStore::payload_schema_declaration().version;
    let bindings = locus_kit::fact_derivation_binding::FactDerivationBindingStore::schema_declaration().version;
    let derivations = crate::derivations::DerivationStore::schema_declaration().version;
    let workers = crate::preferred_worker::PreferredWorkerStore::schema_declaration().version;
    let pre_p14 = pre_p14_composite_schema().version;
    let pre_p11 = pre_p11_composite_schema().version;
    let pre_p06 = pre_p06_composite_schema().version;
    let pre_p03 = pre_p03_composite_schema().version;

    assert_eq!(pre_p14 - pre_p11, canonical + (locus - 22));
    assert_eq!(pre_p11 - pre_p06, wing);
    assert_eq!(pre_p06 - pre_p03, 1 + bindings);
    assert_eq!(pre_p11, composite - (locus - 20) - (derivations - 1) - workers - canonical);
}

/// The composite version is the SUM of the three GLK-composed component
/// versions plus two GLK-owned addends: grants (+1) and matrix_cells
/// (+1) — computed from the LIVE declarations, never restated as a magic
/// number; the layout is frozen structurally by composite_schema_signature_tests.rs.
/// This guards the coupling the global-MAX replication gate depends on:
/// a drift between composite and components would let a fresh estate
/// open at a version the gate rejects.
#[test]
fn composite_version_equals_component_sum() {
    let lk = locus_kit::schema::SCHEMA_VERSION;
    let vk = synapsekit::VectorStore::schema_declaration().version;
    let claims = synapsekit::VectorRepresentationClaims::schema_declaration().version;
    let ck = corpus_kit::attached_declaration().version;
    let mx = MatrixRecordStore::schema_declaration().version;
    let s = composite_schema();
    // Two GLK-owned addends: +1 grants, +matrix_cells version.
    let format = crate::estate_format::EstateFormatStore::schema_declaration().version;
    assert_eq!(s.version, lk + vk + claims + ck + format + 1 + mx
        + crate::derivations::DerivationStore::schema_declaration().version
        + locus_kit::fact_derivation_binding::FactDerivationBindingStore::schema_declaration().version
        + corpus_kit_providers::wing_lexicon_store::WingLexiconStore::payload_schema_declaration().version
        + locus_kit::fact_enumeration::FactCanonicalValueStore::schema_declaration().version
        + crate::preferred_worker::PreferredWorkerStore::schema_declaration().version);
    assert!(s.tables.iter().any(|t| t.name == "grants"));
    // matrix_cells must be in composite for hydration to copy it from durable storage
    assert!(s.tables.iter().any(|t| t.name == "matrix_cells"));
    assert!(s.tables.iter().any(|t| t.name == "glk_estate_format"));
    assert_eq!(s.kit_id, "GeniusLocusKit");
}
