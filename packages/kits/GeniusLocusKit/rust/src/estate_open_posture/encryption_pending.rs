// EstateOpenPosture::encryption_pending: the read-only R-32 pending answer.

use std::path::Path;

use persistence_kit::INSTALL_KEY_FILE;
use persistence_kit::estate_migration::EstateFileState;
use persistence_kit::estate_migration::detect_estate_file_state;

use crate::estate_catalog::EstateBackend;
use crate::estate_catalog::EstateRecord;
use crate::estate_catalog::EstateRecordKind;
use super::EstateOpenPosture;
use super::EstateOpenPostureError;

impl EstateOpenPosture {
    /// Whether a catalog record's estate is encryption pending (R-32),
    /// answered without opening, loading or creating anything: the twin of
    /// Swift's `EstateOpenPosture.encryptionPending(for:)`.
    ///
    /// True exactly when `resolve` would set its `encryption_pending` field:
    /// a registered record whose file's header reads plaintext and whose key
    /// path is occupied (`lstat`, a link not followed; a path that cannot be
    /// inspected counts as occupied, as in `resolve`). Harness builds apply
    /// the same rule, as their branch of `resolve` does. A transient record
    /// has no custody, and a PostgreSQL record keeps no database file, so
    /// both answer false.
    ///
    /// Read-only by construction: it reads the file header and lstats the key
    /// path, and never calls `load_install_key`, `create_install_key` or
    /// `ensure_install_key`, creates no directory and writes no backup
    /// record. So a caller can ask "is this pending" without the window in
    /// which a following `resolve` could mint a key for an absent file.
    ///
    /// Never returns `Err`: the `Result` matches Swift's throwing twin, whose
    /// only throw is a Keychain failure, and the key file this port keeps
    /// custody in has no such failure (an uninspectable key path answers
    /// occupied instead).
    pub fn encryption_pending(record: &EstateRecord) -> Result<bool, EstateOpenPostureError> {
        if let EstateBackend::Postgresql { .. } = record.backend {
            return Ok(false);
        }
        Ok(Self::encryption_pending_file(&record.database_path(), record.kind == EstateRecordKind::Registered))
    }

    /// `encryption_pending` for a database file: plaintext header, registered,
    /// and something at the key path beside it. The rule `resolve_file`'s
    /// plaintext arms apply to `encryption_pending`.
    fn encryption_pending_file(database: &Path, registered: bool) -> bool {
        if !registered || detect_estate_file_state(database) != EstateFileState::Plaintext {
            return false;
        }
        let directory = database.parent().unwrap_or_else(|| Path::new(""));
        Self::key_path_occupied(&directory.join(INSTALL_KEY_FILE))
    }
}
