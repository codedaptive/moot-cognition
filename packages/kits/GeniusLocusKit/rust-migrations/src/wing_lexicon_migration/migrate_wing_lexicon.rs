//! `migrate_wing_lexicon`: installs the wing PPMI payload schema and stamps 1.12.

use std::sync::Arc;
use corpus_kit_providers::wing_lexicon_store::WingLexiconStore;
use genius_locus_kit::estate_format::{EstateFormatStore, EstateFormatVersion};
use genius_locus_kit::hydration::pre_p11_composite_schema;
use persistence_kit::Storage;

use super::WingLexiconMigrationError;

pub fn migrate_wing_lexicon(storage: Arc<dyn Storage>, now_millis: i64)
    -> Result<(), WingLexiconMigrationError> {
    let format = EstateFormatStore::new(Arc::clone(&storage));
    let found = format.read_if_present()
        .map_err(|error| WingLexiconMigrationError::Storage(format!("read format: {error:?}")))?;
    match found {
        Some(EstateFormatVersion::V1_12) => return Ok(()),
        Some(EstateFormatVersion::V1_11) => {},
        other => return Err(WingLexiconMigrationError::UnsupportedFormat(other)),
    }

    let payload = WingLexiconStore::payload_schema_declaration();
    storage.migrate(&payload)
        .map_err(|error| WingLexiconMigrationError::Storage(format!("wing payload: {error:?}")))?;
    storage.migrate(&genius_locus_kit::hydration::historical_migration_schema(pre_p11_composite_schema()))
        .map_err(|error| WingLexiconMigrationError::Storage(format!("composite: {error:?}")))?;
    let version = storage.current_schema_version_for(&payload.kit_id)
        .map_err(|error| WingLexiconMigrationError::Storage(format!("wing version: {error:?}")))?;
    if version < payload.version { return Err(WingLexiconMigrationError::IncompleteSchema); }
    storage.row_store().count("corpus_wing_lexicon_payload", None)
        .map_err(|error| WingLexiconMigrationError::Storage(format!("wing table: {error:?}")))?;
    format.stamp(EstateFormatVersion::V1_12, now_millis)
        .map_err(|error| WingLexiconMigrationError::Storage(format!("stamp: {error:?}")))
}
