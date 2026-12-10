//! `migrate_fact_canonical_values`: installs the canonical-value schema and stamps 1.13.

use std::sync::Arc;

use genius_locus_kit::estate_format::{EstateFormatStore, EstateFormatVersion};
use genius_locus_kit::hydration::pre_p14_composite_schema;
use locus_kit::fact_enumeration::FactCanonicalValueStore;
use persistence_kit::Storage;

use super::FactCanonicalValueMigrationError;

pub fn migrate_fact_canonical_values(storage: Arc<dyn Storage>, now_millis: i64)
    -> Result<(), FactCanonicalValueMigrationError> {
    let format = EstateFormatStore::new(Arc::clone(&storage));
    let found = format.read_if_present()
        .map_err(|error| FactCanonicalValueMigrationError::Storage(format!("read format: {error:?}")))?;
    match found {
        Some(EstateFormatVersion::V1_13) => return Ok(()),
        Some(EstateFormatVersion::V1_12) => {},
        other => return Err(FactCanonicalValueMigrationError::UnsupportedFormat(other)),
    }

    let canonical = FactCanonicalValueStore::schema_declaration();
    storage.migrate(&canonical)
        .map_err(|error| FactCanonicalValueMigrationError::Storage(format!("canonical values: {error:?}")))?;
    storage.migrate(&genius_locus_kit::hydration::historical_migration_schema(pre_p14_composite_schema()))
        .map_err(|error| FactCanonicalValueMigrationError::Storage(format!("composite: {error:?}")))?;
    let version = storage.current_schema_version_for(&canonical.kit_id)
        .map_err(|error| FactCanonicalValueMigrationError::Storage(format!("canonical version: {error:?}")))?;
    if version < canonical.version { return Err(FactCanonicalValueMigrationError::IncompleteSchema); }
    storage.row_store().count("kg_fact_canonical_values", None)
        .map_err(|error| FactCanonicalValueMigrationError::Storage(format!("canonical table: {error:?}")))?;
    format.stamp(EstateFormatVersion::V1_13, now_millis)
        .map_err(|error| FactCanonicalValueMigrationError::Storage(format!("stamp: {error:?}")))
}
