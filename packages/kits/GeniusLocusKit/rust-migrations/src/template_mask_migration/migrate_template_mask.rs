//! `migrate_template_mask`: applies the LocusKit ladder and stamps 1.15.

use std::sync::Arc;
use genius_locus_kit::{
    estate_format::{EstateFormatStore, EstateFormatVersion},
    hydration::{historical_migration_schema, pre_quality_rank_composite_schema},
};
use persistence_kit::Storage;

use super::TemplateMaskMigrationError;

fn failure(e: impl std::fmt::Debug) -> TemplateMaskMigrationError { TemplateMaskMigrationError::Storage(format!("{e:?}")) }

pub fn migrate_template_mask(storage: Arc<dyn Storage>, now_millis: i64) -> Result<(), TemplateMaskMigrationError> {
    let format = EstateFormatStore::new(Arc::clone(&storage));
    match format.read_if_present().map_err(failure)? {
        Some(EstateFormatVersion::V1_15) => return Ok(()),
        Some(EstateFormatVersion::V1_14) => {},
        other => return Err(TemplateMaskMigrationError::UnsupportedFormat(other)),
    }
    storage.migrate(&locus_kit::schema::schema()).map_err(failure)?;
    storage.migrate(&historical_migration_schema(pre_quality_rank_composite_schema())).map_err(failure)?;
    format.stamp(EstateFormatVersion::V1_15, now_millis).map_err(failure)
}
