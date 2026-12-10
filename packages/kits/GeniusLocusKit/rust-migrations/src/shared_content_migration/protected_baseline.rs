// The protected-state folds captured before the migration and refolded at verification.

use persistence_kit::{Storage, TypedValue};
use std::collections::{BTreeMap, BTreeSet};
use std::sync::Arc;
use synapsekit::VectorStore;

use super::storage_failure::storage_failure;
use super::{SharedContentMigrationError, SharedContentMigrationState};

pub(super) fn protected_baseline(
    storage: &Arc<dyn Storage>,
    legacy_vector_keys: &BTreeSet<String>,
) -> Result<BTreeMap<String, String>, SharedContentMigrationError> {
    let mut baseline: BTreeMap<String, String> = BTreeMap::new();
    let inventory =
        persistence_kit::capture_inventory(storage, &["drawers", "associations"], &BTreeMap::new())
            .map_err(|e| {
                storage_failure(SharedContentMigrationState::LegacyInventoryCaptured, e)
            })?;
    for entry in inventory {
        baseline.insert(entry.table, entry.content_fold);
    }
    baseline.insert(
        "vectors:protected".to_string(),
        protected_vectors_fold(storage, legacy_vector_keys)?,
    );
    Ok(baseline)
}

pub(super) fn protected_vectors_fold(
    storage: &Arc<dyn Storage>,
    excluded_keys: &BTreeSet<String>,
) -> Result<String, SharedContentMigrationError> {
    // Pin the DECLARED SynapseKit schema before reading. Row decode forms
    // depend on the connection's accumulated schema view. The baseline capture
    // runs BEFORE any engine has declared the vectors schema, while verification
    // runs AFTER. The same bytes decoded through different views fold
    // differently and fail verification as a false positive. Idempotent migrate
    // makes both folds read through the same declared view.
    storage
        .migrate(&VectorStore::schema_declaration())
        .map_err(|e| storage_failure(SharedContentMigrationState::LegacyInventoryCaptured, e))?;
    let rows = storage
        .row_store()
        .query("vectors", None, &[], None, None)
        .map_err(|e| storage_failure(SharedContentMigrationState::LegacyInventoryCaptured, e))?;
    let mut combined: u64 = 0;
    let excluded_cols: BTreeSet<String> = ["id"].iter().map(|s| s.to_string()).collect();
    for row in &rows {
        let (
            Some(TypedValue::Text(item_id)),
            Some(TypedValue::Int(vector_index)),
            Some(TypedValue::Text(model_id)),
        ) = (
            row.get("item_id"),
            row.get("vector_index"),
            row.get("model_id"),
        )
        else {
            continue;
        };
        let key = format!("{item_id}|{vector_index}|{model_id}");
        if excluded_keys.contains(&key) {
            continue;
        }
        let encoded =
            persistence_kit::database_inventory::canonical_row_encoding(row, &excluded_cols);
        let hash = persistence_kit::layout_signature::fnv1a64_fold(
            encoded.as_bytes(),
            persistence_kit::layout_signature::FNV1A64_OFFSET_BASIS,
        );
        combined = combined.wrapping_add(hash);
    }
    Ok(format!("{combined:016x}"))
}
