// hydration/pre_quality_rank_composite_schema.rs — the frozen 1.15 composite.

use persistence_kit::schema::SchemaDeclaration;
use super::composite_schema;
use super::derivation_hops_after_v1::derivation_hops_after_v1;
/// Frozen 1.15 composite: GeniusLocusKitDerivations v1, before
/// `derivation_results.quality_rank`. The current composite without that
/// column, lower by the derivation hops after v1. The 1.15 → 1.16 capsule's
/// fixtures and frozen 1.15 estates use it.
pub fn pre_quality_rank_composite_schema() -> SchemaDeclaration {
    let mut schema = composite_schema();
    schema.version -= derivation_hops_after_v1();
    for table in &mut schema.tables {
        if table.name == "derivation_results" { table.columns.retain(|column| column.name != "quality_rank"); }
    }
    schema
}
