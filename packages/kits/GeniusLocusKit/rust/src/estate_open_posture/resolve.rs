// EstateOpenPosture::resolve for a catalog record, and the record form's backup seam.

use persistence_kit::InstallKeyBackup;

use crate::estate_catalog::EstateBackend;
use crate::estate_catalog::EstateRecord;
use crate::estate_catalog::EstateRecordKind;
use super::EstateOpenPosture;
use super::EstateOpenPostureError;
use super::EstateOpenPostureKeyOrigin;
#[cfg(test)]
use super::RECORD_FORM_BACKUP;

impl EstateOpenPosture {
    /// Resolve the posture for a catalog record. The record's kind decides
    /// whether a key may be minted at all, and its manifest, when present,
    /// carries the encryption declaration made at create.
    ///
    /// The manifest read is the catalog's gate: a present manifest the
    /// catalog refuses, a linked estate directory, or a symbolic link among the
    /// estate files fails with `ManifestRefused` instead of resolving as
    /// "declares nothing". An absent manifest declares nothing (the encrypted
    /// default); the directory must not be a link, and the files must be
    /// regular files inside it.
    ///
    /// Returns the posture only; `resolve_with_key_origin` also reports how the
    /// key was obtained.
    pub fn resolve(record: &EstateRecord) -> Result<Self, EstateOpenPostureError> {
        Self::resolve_with_key_origin(record).map(|(posture, _)| posture)
    }

    /// `resolve`, also reporting the origin of an encrypted posture's key
    /// (`EstateOpenPostureKeyOrigin`). The origin is `None` for the plaintext
    /// postures. The posture is the one `resolve` returns for the same record.
    pub fn resolve_with_key_origin(record: &EstateRecord) -> Result<(Self, Option<EstateOpenPostureKeyOrigin>), EstateOpenPostureError> {
        if let EstateBackend::Postgresql { .. } = record.backend {
            return Err(EstateOpenPostureError::BackendHasNoDatabaseFile {
                name: record.name.clone(),
                backend: record.backend.kind_name().to_string(),
            });
        }
        let manifest = Self::manifest_encryption_of(record)?;
        let backup = Self::record_form_backup();
        Self::resolve_file_with_key_origin(&record.database_path(), record.kind == EstateRecordKind::Registered, manifest, backup.as_ref())
    }

    /// The backup location the record form passes on. `None` in every
    /// shipping build, so `resolve_file_with_key_origin` uses
    /// `InstallKeyBackup::platform_default()`. A unit test may set a scratch
    /// folder for its own thread (`RECORD_FORM_BACKUP`), so a record-form test
    /// never reads or writes the real `$HOME/.mootx01-key-backup`
    /// (EstateEncryption Caller duty 5).
    fn record_form_backup() -> Option<InstallKeyBackup> {
        #[cfg(test)]
        {
            RECORD_FORM_BACKUP.with(|backup| backup.borrow().clone())
        }
        #[cfg(not(test))]
        {
            None
        }
    }
}
