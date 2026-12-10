
// estate_open_posture.rs — the at-rest posture of an estate about to be
// opened, decided once beside the catalog.
//
// Key custody is the key file `db.key` beside the database
// (`persistence_kit::INSTALL_KEY_FILE`) and its backup record (EstateEncryption
// § 8.3), held through EstateEncryption's custody as PersistenceKit re-exports
// it. PersistenceKit's SQLite backend loads the key at open when anything is at
// the key path. The file's header decides the posture, never the key's
// presence (R-32), and the decision here is which key call may run:
//
// - A transient record (`--db <dir>/<name>`) is plaintext: no key is minted
//   and no key is used. A ciphertext file is refused whether or not a key
//   file sits beside it: a transient estate has no custody to use one with
//   (spec § ESTATE_OPEN_POSTURE, "transient: plaintext only").
// - A registered record whose manifest declares plaintext is created and
//   kept plaintext: the choice made at install or `db create` is honoured
//   rather than encrypting behind the user's back; `mootx01 upgrade` is the
//   only way to change it.
// - Any other registered record is created encrypted. A new estate loads the
//   existing key first (`load_install_key`, which restores a missing key file
//   from its backup, K-6). With neither key nor directory backup record, its own
//   manifest's encrypted declaration refuses before minting, independently of
//   sibling ordering. Without that declaration the first key may be made
//   (`create_install_key`, K-4); an unusable backup record still refuses. That
//   mint refuses, with nothing written, when the directory already holds an
//   encrypted estate (R-78). A ciphertext file gets the EXISTING key only
//   (`load_install_key`), and a key
//   that cannot be loaded or restored is a hard stop with the library's fix-it
//   text (K-7). Minting a key for a file encrypted under another would hand
//   SQLCipher a wrong key and the open would fail looking like corruption.
// - A plaintext file opens plaintext whether or not a key exists. A registered
//   estate with something at its key path reports encryption pending
//   (`ENCRYPTION_PENDING_NOTICE`, R-32); its key is not loaded.
// - The manifest is a gate, not a hint: `resolve` and `resolve_with_key_origin`
//   refuse a record whose `estate.json` the catalog refuses (unknown key,
//   foreign name, a linked estate directory, a symlinked estate file) with
//   `ManifestRefused` instead of reading it as "declares nothing". An absent
//   manifest is not a refusal: the estate directory must still not be a link,
//   and the estate files that exist must be regular files inside it.
// - A zero-length estate file that another name also links to is refused with
//   `EstateFileHasOtherLinks` before any key call, for every record kind and
//   in harness builds too (R-55, EstateEncryption Caller duty 9).
//   EstateEncryption classifies that file `Ciphertext` and carries no reason,
//   so this module checks the link count itself to word the refusal. Opening
//   it would load the key and let SQLite create a keyed estate in an inode
//   another name reaches. Unix only: Windows std has no stable link count, so
//   there the classifier calls the file `Empty` and it opens as a new estate.
// - An estate file that is absent or zero-length, with its
//   `<estate>.pre-encryption` aside sitting beside it, is refused with
//   `PreEncryptionOrphan` before any key call, for every record kind and in
//   harness builds too (R-93 and T13, EstateEncryption Caller duty 12). The
//   aside is then the only copy of the estate, and a new estate minted at the
//   canonical path would bury it. Nothing is written. The refusal text is
//   EstateEncryption's, carried as given.
//
// HARNESS BUILDS (`--features harness-keyfile`) consult the key path beside
// the database before the record's kind, for every record: the benchmark
// harness serves scratch estates it converted moments earlier. Off in every
// shipping build; the feature is declared in this crate's Cargo.toml and no
// product crate enables it.
//
// KEY ORIGIN. `resolve_with_key_origin` and `resolve_file_with_key_origin` also
// return how an encrypted posture's key was obtained, as
// `EstateOpenPostureKeyOrigin`: `Minted` when this call created the estate's
// first key, `Existing` when a key already at the key path was used,
// `RecreatedFromBackup` when a missing key file was rewritten from its backup
// record (K-6), and `RestoredFromBackup` when an unusable key file was left in
// place and the key taken from the backup (K-2, K-6). The origin is `None`
// exactly for the plaintext postures, which load and mint nothing. It is a
// report beside the posture and never changes which posture is returned. A
// harness build with an encrypted posture and something at the key path
// reports `Existing`: the harness loads nothing there, so `Existing` means
// custody was found at the key path, not that this call read it.
//
// The decision table is pinned by `Tests/Conformance/estate_open_posture_fixture.json`.
//
// Never prompts and never migrates: serve runs as a service with no TTY.

#[cfg(test)]
use persistence_kit::InstallKeyBackup;

mod accessors;
mod encryption_pending;
mod encryption_pending_notice;
mod estate_open_posture_error;
mod estate_open_posture_key_origin;
mod estate_open_posture_kind;
mod key_custody;
mod manifest_encryption_of;
mod provide_new_estate_key;
mod resolve;
mod resolve_file;

#[cfg(test)]
mod test_support;
#[cfg(test)]
mod refusal_test_support;
#[cfg(test)]
mod posture_fixture_tests;
#[cfg(test)]
mod orphan_tests;
#[cfg(test)]
mod key_custody_tests;
#[cfg(test)]
mod encryption_pending_tests;
#[cfg(test)]
mod record_kind_tests;
#[cfg(test)]
mod key_origin_tests;
#[cfg(test)]
mod mint_refusal_tests;
#[cfg(test)]
mod backup_record_path_tests;
#[cfg(test)]
mod own_manifest_tests;

pub use estate_open_posture_kind::EstateOpenPostureKind;
pub use estate_open_posture_key_origin::EstateOpenPostureKeyOrigin;
pub use encryption_pending_notice::ENCRYPTION_PENDING_NOTICE;
pub use estate_open_posture_error::EstateOpenPostureError;

#[cfg(test)]
thread_local! {
    /// Unit-test seam only, absent from every other build: the backup location
    /// `resolve_with_key_origin` passes for the thread that set it, read by
    /// `record_form_backup`. Per thread, so tests the harness runs in parallel
    /// each keep their own scratch folder. `None` is the shipping behaviour,
    /// the platform default.
    static RECORD_FORM_BACKUP: std::cell::RefCell<Option<InstallKeyBackup>> = const { std::cell::RefCell::new(None) };
}

/// The decision: the posture taken and whether the open is plaintext.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct EstateOpenPosture {
    pub kind: EstateOpenPostureKind,
    /// True for a registered `ExistingPlaintext` estate with something at its
    /// key path: the estate is meant to be encrypted and `mootx01 upgrade`
    /// will encrypt it with that key (R-32). The twin of PersistenceKit's
    /// `Storage::encryption_pending()` for the same file, decided before the
    /// open. Always false for every other kind.
    pub encryption_pending: bool,
}
