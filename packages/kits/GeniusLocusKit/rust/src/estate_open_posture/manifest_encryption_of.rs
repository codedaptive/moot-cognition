// EstateOpenPosture::manifest_encryption_of: the record's declaration through the catalog gate.

use crate::estate_catalog::EstateCatalog;
use crate::estate_catalog::EstateManifestEncryption;
use crate::estate_catalog::EstateRecord;
use super::EstateOpenPosture;
use super::EstateOpenPostureError;

impl EstateOpenPosture {
    /// The record's encryption declaration, or `None` when its manifest is
    /// absent. Returns `ManifestRefused` when the catalog refuses the manifest
    /// or the files beside it; absence never bypasses the catalog's file gate.
    pub fn manifest_encryption_of(record: &EstateRecord) -> Result<Option<EstateManifestEncryption>, EstateOpenPostureError> {
        let outcome = if record.manifest_path().exists() {
            EstateCatalog::read_manifest(record).map(|m| Some(m.encryption))
        } else {
            EstateCatalog::verify_files_stay_inside(record).map(|()| None)
        };
        outcome.map_err(EstateOpenPostureError::ManifestRefused)
    }
}
