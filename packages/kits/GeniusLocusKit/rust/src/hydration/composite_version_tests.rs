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

    assert_eq!(pre_p14 - pre_p11, canonical);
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

/// Swift twin: `historicalThresholdsHoldAtShippedValues`.
/// Each frozen composite keeps the version it shipped with. Literals from the
/// component declarations' literal versions, every component at its current
/// declared version except LocusKit and GeniusLocusKitDerivations (v1):
///   VectorStore 7, claims 1, CorpusKitAttached 15 (index state 4 + coverage 1
///   + configuration 1 + inverted index 1 + basis 4 + counts 4), estate format 1,
///   grants 1, matrix records 2, derivations 1, fact bindings 1, wing lexicon 1,
///   canonical values 1, preferred workers 1: 32 besides LocusKit.
///   1.15: LocusKit 22 + 32 = 54.
///   1.14: LocusKit 21 + 32 = 53.
///   1.13: LocusKit 20 + 32 - preferred workers 1 = 51.
#[test]
fn historical_thresholds_hold_at_shipped_values() {
    assert_eq!(pre_quality_rank_composite_schema().version, 54, "1.15");
    assert_eq!(pre_template_mask_composite_schema().version, 53, "1.14");
    assert_eq!(pre_p14_composite_schema().version, 51, "1.13");
}

/// Swift twin: `frozenSelectionPicksEachLayout`.
/// Each frozen layout's own version selects that layout, and the 1.15, 1.14
/// and 1.13 rows carry the columns and tables their formats shipped with.
#[test]
fn frozen_selection_picks_each_layout() {
    use persistence_kit::layout_signature::layout_signature_text;
    let has = |schema: &persistence_kit::schema::SchemaDeclaration, table: &str, column: &str| schema.tables.iter()
        .any(|t| t.name == table && t.columns.iter().any(|c| c.name == column));
    let rows = [("pre_p03", pre_p03_composite_schema()), ("pre_p06", pre_p06_composite_schema()),
        ("pre_p11", pre_p11_composite_schema()), ("pre_p14", pre_p14_composite_schema()),
        ("pre_template_mask", pre_template_mask_composite_schema()),
        ("pre_quality_rank", pre_quality_rank_composite_schema()), ("composite", composite_schema())];
    for (name, row) in &rows {
        let picked = frozen_composite_schema(row.version);
        assert_eq!(picked.version, row.version, "{name}");
        assert_eq!(layout_signature_text(&picked), layout_signature_text(row), "{name}");
    }
    let picked_1_15 = frozen_composite_schema(rows[5].1.version);
    assert!(has(&picked_1_15, "kg_facts", "template_bitmap"), "pre_quality_rank: kg_facts.template_bitmap");
    assert!(!has(&picked_1_15, "derivation_results", "quality_rank"), "pre_quality_rank: derivation_results.quality_rank");
    let picked_1_14 = frozen_composite_schema(rows[4].1.version);
    assert!(!has(&picked_1_14, "kg_facts", "template_bitmap"), "pre_template_mask: kg_facts.template_bitmap");
    let picked_1_13 = frozen_composite_schema(rows[3].1.version);
    assert!(!has(&picked_1_13, "kg_facts", "derivation_result_id"), "pre_p14: kg_facts.derivation_result_id");
    assert!(!picked_1_13.tables.iter().any(|t| ["model_provider_registrations", "derivation_work_claims"].contains(&t.name.as_str())),
        "pre_p14: preferred-worker tables");
}
