// EstateOpenPosture::provide_new_estate_key: the key for a registered new estate.

use std::path::Path;

use persistence_kit::INSTALL_KEY_FILE;
use persistence_kit::InstallKeyBackup;
use persistence_kit::create_install_key;
use persistence_kit::estate_migration::MigrationError;
use persistence_kit::load_install_key;

use crate::estate_catalog::EstateCatalogNames;
use crate::estate_catalog::EstateManifestEncryption;
use super::EstateOpenPosture;
use super::EstateOpenPostureError;
use super::EstateOpenPostureKeyOrigin;

impl EstateOpenPosture {
    /// The key for a registered NEW estate. Load first so a usable backup still
    /// restores the key (K-6). If there is no key and the directory backup
    /// record `load_install_key` named is absent, the own manifest's encrypted
    /// declaration refuses before any mint scan, independently of which sibling
    /// sorts first. That record's path comes from `unrecoverable_record_path`,
    /// never from the error's display text. A present or uninspectable backup
    /// record is left to `create_install_key`, preserving `InstallKeyExists`
    /// for unusable records. Anything at the key path is never replaced (K-1/2/3).
    /// With no encrypted declaration, `create_install_key` still applies R-78,
    /// mapped to `InstallKeyRefusedBesideEncryptedEstate` with its text unchanged.
    /// Returns `Minted` only when this call created the first key (K-4).
    pub(super) fn provide_new_estate_key(database: &Path, manifest: Option<EstateManifestEncryption>, backup: Option<&InstallKeyBackup>) -> Result<EstateOpenPostureKeyOrigin, EstateOpenPostureError> {
        let directory = database.parent().unwrap_or_else(|| Path::new(""));
        let key = directory.join(INSTALL_KEY_FILE);
        let map_error = |e: MigrationError| match &e {
            MigrationError::InstallKeyMissingForEncryptedEstate { estate, .. } =>
                EstateOpenPostureError::InstallKeyRefusedBesideEncryptedEstate {
                    key: key.clone(), estate: estate.clone(), detail: e.to_string(),
                },
            _ => EstateOpenPostureError::KeyFileUnavailable { key: key.clone(), detail: e.to_string() },
        };
        let backup = Self::backup_location(backup).map_err(&map_error)?;
        match load_install_key(directory, &backup) {
            Ok(loaded) => Ok(Self::key_origin_of(loaded.source)),
            Err(MigrationError::InstallKeyUnrecoverable { backup: location, .. }) if !Self::key_path_occupied(&key) => {
                // The refusal needs this directory's backup record to be
                // absent. The error names that record as display text, so its
                // path is derived from `backup` (`unrecoverable_record_path`) and
                // inspected without following links. Anything there, even a
                // dangling link, is custody that `create_install_key` must report
                // as `InstallKeyExists`, not overwrite; a path that cannot be
                // inspected counts as occupied too. A location that cannot be
                // derived proves nothing and falls through as well. No key is
                // minted there either: the R-78 scan refuses beside this
                // encrypted manifest, or refuses because it cannot read it.
                //
                // Only a `Directory` backup is inspected, and it is the only
                // variant on the Rust port's targets: `Registry` is
                // `#[cfg(windows)]` in EstateEncryption. Under `Registry`,
                // `create_install_key` decides. A present record refuses as
                // `InstallKeyExists`. An absent one reaches the R-78 scan, which
                // refuses beside this manifest as
                // `InstallKeyRefusedBesideEncryptedEstate`, or as
                // `KeyFileUnavailable` for a manifest over the scan's size limit.
                if manifest == Some(EstateManifestEncryption::Encrypted)
                    && Self::unrecoverable_record_path(&backup, &location)
                        .is_some_and(|record| !Self::key_path_occupied(&record))
                {
                    return Err(EstateOpenPostureError::EncryptedManifestWithoutKey {
                        database: database.to_path_buf(), manifest: directory.join(EstateCatalogNames::MANIFEST),
                    });
                }
                create_install_key(directory, &backup).map(|_| EstateOpenPostureKeyOrigin::Minted).map_err(map_error)
            }
            Err(e) => Err(map_error(e)),
        }
    }
}
