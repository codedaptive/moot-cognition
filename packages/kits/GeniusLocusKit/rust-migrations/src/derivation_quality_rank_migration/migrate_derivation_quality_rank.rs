//! `migrate_derivation_quality_rank`: applies the derivation ladder and stamps 1.16.

use std::sync::Arc;
use genius_locus_kit::{
    derivations::DerivationStore,
    estate_format::{EstateFormatStore, EstateFormatVersion},
    hydration::composite_schema,
};
use persistence_kit::Storage;

use super::DerivationQualityRankMigrationError;

fn failure(e: impl std::fmt::Debug) -> DerivationQualityRankMigrationError {
    DerivationQualityRankMigrationError::Storage(format!("{e:?}"))
}

pub fn migrate_derivation_quality_rank(storage: Arc<dyn Storage>, now_millis: i64)
    -> Result<(), DerivationQualityRankMigrationError> {
    let format = EstateFormatStore::new(Arc::clone(&storage));
    match format.read_if_present().map_err(failure)? {
        Some(EstateFormatVersion::V1_16) => return Ok(()),
        Some(EstateFormatVersion::V1_15) => {},
        other => return Err(DerivationQualityRankMigrationError::UnsupportedFormat(other)),
    }
    storage.migrate(&DerivationStore::schema_declaration()).map_err(failure)?;
    storage.migrate(&composite_schema()).map_err(failure)?;
    format.stamp(EstateFormatVersion::V1_16, now_millis).map_err(failure)
}
