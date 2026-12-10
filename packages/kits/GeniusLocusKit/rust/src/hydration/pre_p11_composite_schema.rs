// hydration/pre_p11_composite_schema.rs — the frozen 1.12 composite and the LocusKit hop count it
// subtracts.

use persistence_kit::schema::SchemaDeclaration;
use super::{composite_schema, pre_p14_composite_schema};
use super::derivation_hops_after_v1::derivation_hops_after_v1;
/// Composite version addends for LocusKit hops after the pre-fact-marker layout
/// (LocusKit v20). Every composite from format 1.12 down subtracts them; a
/// later LocusKit hop raises the count by itself, so those versions do not
/// move. Swift twin: `GeniusLocusKitSchema.locusHopsAfterPreP14`.
fn locus_hops_after_pre_p14() -> i32 {
    locus_kit::schema::SCHEMA_VERSION - 20
}

/// Frozen 1.12 composite: the frozen 1.13 tables without the canonical-value
/// store. Its version is the current composite less the LocusKit hops after
/// v20, the derivation hops after v1, the preferred-worker and the
/// canonical-value addends, as Swift `preP11EstateSchemaDeclaration` computes it.
pub fn pre_p11_composite_schema() -> SchemaDeclaration {
    let mut schema = pre_p14_composite_schema();
    let canonical = locus_kit::fact_enumeration::FactCanonicalValueStore::schema_declaration();
    let workers = crate::preferred_worker::PreferredWorkerStore::schema_declaration();
    schema.version = composite_schema().version - locus_hops_after_pre_p14() - derivation_hops_after_v1()
        - workers.version - canonical.version;
    schema.tables.retain(|table| !canonical.tables.iter().any(|old| old.name == table.name));
    schema.indices.retain(|index| !canonical.indices.iter().any(|old| old.name == index.name));
    schema
}
