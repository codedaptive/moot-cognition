// hydration/pre_quality_rank_composite_schema.rs — the frozen 1.15 composite.

use persistence_kit::schema::SchemaDeclaration;
use super::composite_schema;
use super::derivation_hops_after_v1::derivation_hops_after_v1;

/// Composite version addends for LocusKit hops after v22. Format 1.15 shipped
/// with LocusKit v22; later LocusKit hops carry no format of their own, so
/// they must not move this frozen version or the ones derived from it.
/// Swift twin: `GeniusLocusKitSchema.locusHopsAfterV22`.
fn locus_hops_after_v22() -> i32 {
    locus_kit::schema::SCHEMA_VERSION - 22
}

/// Frozen 1.15 composite: LocusKit v22 and GeniusLocusKitDerivations v1,
/// before `derivation_results.quality_rank`. The current composite without
/// that column, lower by the LocusKit hops after v22 and the derivation hops
/// after v1. The 1.15 → 1.16 capsule's fixtures and frozen 1.15 estates use it.
pub fn pre_quality_rank_composite_schema() -> SchemaDeclaration {
    let mut schema = composite_schema();
    schema.version -= locus_hops_after_v22() + derivation_hops_after_v1();
    for table in &mut schema.tables {
        if table.name == "derivation_results" { table.columns.retain(|column| column.name != "quality_rank"); }
    }
    schema
}
