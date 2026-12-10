// EstateOpenPosture::resolve_file: the posture decision for a database file.

use std::path::Path;

use persistence_kit::INSTALL_KEY_FILE;
use persistence_kit::InstallKeyBackup;
use persistence_kit::check_pre_encryption_orphan;
use persistence_kit::estate_migration::EstateFileState;
use persistence_kit::estate_migration::MigrationError;
use persistence_kit::estate_migration::detect_estate_file_state;

use crate::estate_catalog::EstateManifestEncryption;
use super::EstateOpenPosture;
use super::EstateOpenPostureError;
use super::EstateOpenPostureKeyOrigin;
use super::EstateOpenPostureKind;

impl EstateOpenPosture {
    /// Resolve the posture for a database file, without the key origin.
    /// `resolve_file_with_key_origin` also reports how an encrypted posture's key was obtained.
    pub fn resolve_file(database: &Path, registered: bool, manifest: Option<EstateManifestEncryption>, backup: Option<&InstallKeyBackup>) -> Result<Self, EstateOpenPostureError> {
        Self::resolve_file_with_key_origin(database, registered, manifest, backup).map(|(posture, _)| posture)
    }

    /// Resolve the posture for a database file, and report how an encrypted
    /// posture's key was obtained (`EstateOpenPostureKeyOrigin`, `None` for the
    /// plaintext postures; it never changes which posture is returned).
    /// `registered` says whether this machine owns the estate and so may hold
    /// a key for it. `manifest` is the catalog-read encryption declaration, or
    /// `None` for an absent manifest; an absent declaration defaults to encrypted
    /// but is distinct from a present encrypted declaration when minting a key.
    /// `backup` is where
    /// the key's backup record lives (EstateEncryption § 8.3); `None` means
    /// `InstallKeyBackup::platform_default()`, resolved only when a key is
    /// loaded or created, so a plaintext or transient open never needs `HOME`.
    /// A test or harness passes a folder in its scratch directory (Caller
    /// duty 5); `SqliteStorage` must be given the same location.
    ///
    /// The posture is decided from the file's header, never from the key's
    /// presence (R-32). The key is then loaded with `load_install_key`, which
    /// restores a missing or damaged key file from its backup (K-6) and never
    /// creates one. Only a registered NEW estate (absent or empty file) with
    /// nothing at the key path and nothing to restore gets a first key, from
    /// `create_install_key`. An existing encrypted estate never does: minting
    /// for a file encrypted under another key would hand SQLCipher a wrong key.
    /// A present encrypted declaration with neither key nor directory backup
    /// record is refused as `EncryptedManifestWithoutKey` before minting, regardless
    /// of sibling ciphertext ordering or the mint scan's manifest size limit.
    /// A usable backup still restores; an unusable record keeps `InstallKeyExists`.
    /// Without that declaration, `create_install_key` still refuses beside an
    /// encrypted estate (R-78), as `InstallKeyRefusedBesideEncryptedEstate`.
    /// Nothing is written by either refusal.
    ///
    /// A zero-length file with other links fails with `EstateFileHasOtherLinks`,
    /// and a file that is absent or zero-length, with its `.pre-encryption` aside
    /// sitting beside it, fails with `PreEncryptionOrphan`. Both checks run before
    /// anything else, harness builds included, so nothing is loaded, restored or
    /// created: the harness branch below may create a key (R-55, EstateEncryption
    /// Caller duty 9; R-93, EstateEncryption Caller duty 12).
    pub fn resolve_file_with_key_origin(database: &Path, registered: bool, manifest: Option<EstateManifestEncryption>, backup: Option<&InstallKeyBackup>) -> Result<(Self, Option<EstateOpenPostureKeyOrigin>), EstateOpenPostureError> {
        if Self::is_empty_file_with_other_links(database) {
            return Err(EstateOpenPostureError::EstateFileHasOtherLinks { database: database.to_path_buf() });
        }
        // R-93 and T13: the guard's only refusal is `PreEncryptionOrphan`, so the
        // `if let` binds that one variant. Its `Ok` falls through to the posture
        // decision: the canonical name is neither absent nor a zero-length regular
        // file, or no aside sits beside it.
        if let Err(MigrationError::PreEncryptionOrphan { recovery }) = check_pre_encryption_orphan(database) {
            return Err(EstateOpenPostureError::PreEncryptionOrphan { database: database.to_path_buf(), recovery });
        }
        let directory = database.parent().unwrap_or_else(|| Path::new(""));
        let key = directory.join(INSTALL_KEY_FILE);
        let key_path_occupied = Self::key_path_occupied(&key);
        #[cfg(feature = "harness-keyfile")]
        {
            // HARNESS BUILDS ONLY. Anything at the key path is custody for
            // any record kind, consulted before the transient rule below, so
            // the harness can serve a scratch estate it converted. The file's
            // state and the manifest's declaration still decide as below; a
            // link or other non-key entry there reaches `SqliteStorage`, whose
            // `load_install_key` reports it (K-3).
            if key_path_occupied {
                let (kind, encryption_pending) = match detect_estate_file_state(database) {
                    EstateFileState::Plaintext => (EstateOpenPostureKind::ExistingPlaintext, registered),
                    EstateFileState::Ciphertext => (EstateOpenPostureKind::ExistingEncrypted, false),
                    EstateFileState::Absent | EstateFileState::Empty if manifest == Some(EstateManifestEncryption::Plaintext) => (EstateOpenPostureKind::NewPlaintextDeclared, false),
                    EstateFileState::Absent | EstateFileState::Empty => (EstateOpenPostureKind::NewEncrypted, false),
                };
                // The harness loads nothing here: `SqliteStorage` loads the key at
                // open. An encrypted posture reports `Existing`, meaning custody
                // was found at the key path, not that this call read it.
                let origin = match kind {
                    EstateOpenPostureKind::NewEncrypted | EstateOpenPostureKind::ExistingEncrypted => Some(EstateOpenPostureKeyOrigin::Existing),
                    EstateOpenPostureKind::NewPlaintextDeclared | EstateOpenPostureKind::ExistingPlaintext => None,
                };
                return Ok((EstateOpenPosture { kind, encryption_pending }, origin));
            }
        }
        let (posture, origin) = match detect_estate_file_state(database) {
            // A key beside a plaintext file does not make the open keyed: the
            // estate opens plaintext and reports encryption pending, which
            // `mootx01 upgrade` clears (R-32). The key is not loaded. A
            // transient estate has no custody, so nothing is pending for it.
            EstateFileState::Plaintext => (EstateOpenPosture {
                kind: EstateOpenPostureKind::ExistingPlaintext,
                encryption_pending: registered && key_path_occupied,
            }, None),
            EstateFileState::Ciphertext => {
                if !registered {
                    // A transient estate has no custody, so a key file beside a
                    // transient ciphertext database is not consulted.
                    return Err(EstateOpenPostureError::EncryptedEstateKeyMissing {
                        database: database.to_path_buf(), key,
                        detail: "transient estates carry no key; only a registered estate may be encrypted".to_string(),
                    });
                }
                // The EXISTING key only. A key file that is absent or damaged
                // is restored from its backup (K-6); with no usable backup the
                // load fails with the library's fix-it text, which is final
                // (Caller duty 2). Nothing here creates a key.
                let origin = Self::load_existing_key(directory, backup).map_err(|e| match e {
                    MigrationError::InstallKeyUnrecoverable { .. } => EstateOpenPostureError::EncryptedEstateKeyMissing {
                        database: database.to_path_buf(), key: key.clone(), detail: e.to_string(),
                    },
                    other => EstateOpenPostureError::KeyFileUnavailable { key: key.clone(), detail: other.to_string() },
                })?;
                (EstateOpenPosture { kind: EstateOpenPostureKind::ExistingEncrypted, encryption_pending: false }, Some(origin))
            }
            // A zero-length file holds no data and SQLite opens it as a fresh
            // database, so it is a NEW estate exactly as an absent one.
            EstateFileState::Absent | EstateFileState::Empty => {
                if !registered || manifest == Some(EstateManifestEncryption::Plaintext) {
                    (EstateOpenPosture { kind: EstateOpenPostureKind::NewPlaintextDeclared, encryption_pending: false }, None)
                } else {
                    std::fs::create_dir_all(directory).map_err(|e| EstateOpenPostureError::KeyFileUnavailable {
                        key: key.clone(), detail: e.to_string(),
                    })?;
                    let origin = Self::provide_new_estate_key(database, manifest, backup)?;
                    // The SQLite backend loads this key and creates the file keyed.
                    (EstateOpenPosture { kind: EstateOpenPostureKind::NewEncrypted, encryption_pending: false }, Some(origin))
                }
            }
        };
        Ok((posture, origin))
    }
}
