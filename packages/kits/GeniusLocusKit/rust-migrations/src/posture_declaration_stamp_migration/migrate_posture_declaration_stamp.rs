//! `migrate_posture_declaration_stamp`: stamps 1.19 on a 1.18 estate.

use std::sync::Arc;

use genius_locus_kit::estate_format::{EstateFormatStore, EstateFormatVersion};
use persistence_kit::Storage;

use super::{PostureDeclarationStampMigrationError, PostureDeclarationStampMigrationReport};

fn failure(e: impl std::fmt::Debug) -> PostureDeclarationStampMigrationError {
    PostureDeclarationStampMigrationError::Storage(format!("{e:?}"))
}

/// Stamps 1.19 on a 1.18 estate, does nothing on a 1.19 estate, and returns
/// `PostureDeclarationStampMigrationError::UnsupportedFormat` for any other
/// stamp or none, before any write.
pub fn migrate_posture_declaration_stamp(storage: Arc<dyn Storage>, now_millis: i64)
    -> Result<PostureDeclarationStampMigrationReport, PostureDeclarationStampMigrationError> {
    let format = EstateFormatStore::new(storage);
    match format.read_if_present().map_err(failure)? {
        Some(EstateFormatVersion::V1_19) => return Ok(PostureDeclarationStampMigrationReport::default()),
        Some(EstateFormatVersion::V1_18) => {}
        other => return Err(PostureDeclarationStampMigrationError::UnsupportedFormat(other)),
    }
    format.stamp(EstateFormatVersion::V1_19, now_millis).map_err(failure)?;
    Ok(PostureDeclarationStampMigrationReport { stamped: true })
}
