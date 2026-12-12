// hydration/frozen_composite_schema.rs — the composite a frozen estate opens with.

use persistence_kit::schema::SchemaDeclaration;
use super::{composite_schema, pre_p03_composite_schema, pre_p06_composite_schema,
    pre_p11_composite_schema, pre_p14_composite_schema, pre_quality_rank_composite_schema,
    pre_template_mask_composite_schema};

/// The historical composite for a frozen estate's stored GeniusLocusKit
/// ledger version. `open_existing` requires the ledger version to equal the
/// declaration's, so each frozen layout keeps the version it shipped with:
/// below pre_p06 → pre_p03; below pre_p11 → pre_p06 (1.11); below pre_p14 →
/// pre_p11 (1.12); below pre_template_mask → pre_p14 (1.13); below
/// pre_quality_rank → pre_template_mask (1.14); below the current version →
/// pre_quality_rank (1.15); otherwise the current one.
/// Swift twin: `GeniusLocusKitSchema.frozenEstateSchemaDeclaration(storedVersion:)`.
pub(crate) fn frozen_composite_schema(stored: i32) -> SchemaDeclaration {
    let current = composite_schema();
    let pre_template_mask = pre_template_mask_composite_schema();
    let pre_quality_rank = pre_quality_rank_composite_schema();
    if stored < pre_p06_composite_schema().version { return pre_p03_composite_schema(); }
    if stored < pre_p11_composite_schema().version { return pre_p06_composite_schema(); }
    if stored < pre_p14_composite_schema().version { return pre_p11_composite_schema(); }
    if stored < pre_template_mask.version { return pre_p14_composite_schema(); }
    if stored < pre_quality_rank.version { return pre_template_mask; }
    if stored < current.version { return pre_quality_rank; }
    current
}
