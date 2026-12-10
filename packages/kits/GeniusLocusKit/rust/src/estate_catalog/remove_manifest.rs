// EstateCatalog::remove_manifest: delete the manifest of an estate with no database.

use std::fs;
use std::io;
use std::path::Path;

use super::EstateBackend;
use super::EstateCatalog;
use super::EstateCatalogError;
use super::EstateRecord;
use super::EstateRecordKind;
use super::lexical_directory_key::lexical_directory_key;

impl EstateCatalog {
    /// Delete `estate.json` of the registered SQLite estate matching `expected`,
    /// the record the caller inspected, whose database file is absent. Writes
    /// nothing and touches no other file. These validation refusals precede removal:
    /// - `UnknownName` when no registered record carries `expected.name`; a
    ///   transient record of the same name does not count, even if expected.
    /// - `RecordMismatch` when `expected` is not registered, or its directory
    ///   under `lexical_directory_key` (`.` dropped, a `..` cancels the normal
    ///   component before it, a `..` at the root clamps to the root) or its full
    ///   backend differs from the registered record. This check precedes all
    ///   filesystem and backend gates; symbolic-link aliases, case variants and
    ///   Unicode-equivalent spellings do not match. The error carries both
    ///   records' directories as held, not their comparison keys.
    /// - `NotSqliteEstate` when the matching estate is not on SQLite.
    /// - `DatabaseFilePresent` when anything is at the database path.
    /// - `UnreadableEstateManifest` when `verify_files_stay_inside` refuses the
    ///   estate (a symbolic-linked directory or owned file), when the manifest
    ///   path holds something other than a regular file, or when the lstat of
    ///   the database or manifest path fails for a reason other than "no such
    ///   file".
    ///
    /// For a matching record, no manifest or no estate directory is success and
    /// creates nothing. A failed removal is `UnwritableCatalog` naming the manifest.
    /// The comparison uses this receiver's in-memory snapshot without reloading
    /// the catalog; it provides no atomicity guarantee against concurrent changes.
    pub fn remove_manifest(&self, expected: &EstateRecord) -> Result<(), EstateCatalogError> {
        // Kind-filtered like `require_registered`: after `open_selecting` a
        // transient record of the same name sits first, and `record_named`
        // would return it.
        let record = self
            .records
            .iter()
            .find(|r| r.kind == EstateRecordKind::Registered && r.name == expected.name)
            .ok_or_else(|| EstateCatalogError::UnknownName(expected.name.clone()))?;
        // Public record fields can bypass constructor normalisation. Compare
        // both directories by `lexical_directory_key`, where a `..` at the root
        // clamps to the root, without filesystem alias resolution.
        if expected.kind != EstateRecordKind::Registered
            || lexical_directory_key(&expected.directory) != lexical_directory_key(&record.directory)
            || expected.backend != record.backend
        {
            return Err(EstateCatalogError::RecordMismatch {
                name: expected.name.clone(),
                expected_directory: expected.directory.clone(),
                actual_directory: record.directory.clone(),
            });
        }
        // A PostgreSQL estate keeps its data behind a connection string, so no
        // file in its directory shows whether it holds any.
        if record.backend != EstateBackend::Sqlite {
            return Err(EstateCatalogError::NotSqliteEstate(record.name.clone()));
        }
        // `symlink_metadata` describes the path itself without following a link,
        // so a dangling link counts as present. Only the database file is
        // checked; its sidecars and the queue, vectors and lease files are not.
        // Only "no such file" (ENOENT, `NotFound`) proves absence; any other
        // lstat failure proves neither, so the call refuses.
        let database = record.database_path();
        let cannot_check = |path: &Path, error: io::Error| EstateCatalogError::UnreadableEstateManifest {
            path: record.manifest_path(),
            detail: format!("cannot tell whether {} exists: {error}; nothing removed", path.display()),
        };
        match fs::symlink_metadata(&database) {
            Ok(_) => return Err(EstateCatalogError::DatabaseFilePresent { path: database }),
            Err(error) if error.kind() == io::ErrorKind::NotFound => {}
            Err(error) => return Err(cannot_check(&database, error)),
        }
        Self::verify_files_stay_inside(record)?;
        let manifest = record.manifest_path();
        let metadata = match fs::symlink_metadata(&manifest) {
            Ok(metadata) => metadata,
            Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(()),
            Err(error) => return Err(cannot_check(&manifest, error)),
        };
        if !metadata.file_type().is_file() {
            return Err(EstateCatalogError::UnreadableEstateManifest {
                path: manifest,
                detail: "not a regular file; left in place".to_string(),
            });
        }
        // The file is removed without being read: its content is not consulted.
        fs::remove_file(&manifest)
            .map_err(|e| EstateCatalogError::UnwritableCatalog { path: manifest.clone(), detail: e.to_string() })
    }
}
