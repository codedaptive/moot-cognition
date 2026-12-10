
// estate_catalog.rs — the registry of estates: which estates exist, what they
// are called, and where each one lives. The registry operations store and
// retrieve records and never create, open, move or delete an estate's files.
// The manifest calls are the exception, and only for `estate.json`:
// `read_manifest` reads it, `write_manifest` writes it and `remove_manifest`
// deletes it. The catalog never opens an estate database.
//
// On-disk layout of the configuration directory and each estate directory.
//
// - The configuration directory is computed from the platform and the
//   product identity (`moot_product_identity::storage::configuration_directory`),
//   never passed in, stored or moved. It holds `estatecatalog.json`.
// - The default database location is recorded inside the catalog file as an
//   absolute path, `<configuration>/databases` on first run. Bare estate
//   names resolve under it. `move_default` refuses in this version.
// - What each open writes: `open()` and `open_selecting` create the catalog
//   file (and the configuration directory) on a first run; `open_frozen()`
//   and `open_frozen_selecting`, the frozen posture's opens, never write and,
//   with no catalog file, return the first-run catalog in memory.
// - `estate.json` inside every estate directory is the estate's own manifest.
// - Registered records live in the file; transient records come from
//   `--db <path>/<name>` for one invocation and are never written.
// - A record names its backend: SQLite (the default) keeps the database in
//   the directory; PostgreSQL keeps it at a connection string on the record.
// - `--db <value>` and `register <value>` share `EstateSelector`: the value
//   splits into a path and a name (the last component). A bare `~` or a
//   leading `~/` is the process home; `~user` is a literal component (Linux
//   conventions, no user-database lookup). `registered_record_selecting`
//   answers whether a value names a registered estate, by name or by the
//   canonical path of its directory, and `open_selecting` asks it first: a
//   registered name, or a path that is a registered record's directory,
//   selects that record; any other path attaches a transient record at
//   `path/name/`; an unregistered bare name is refused.
//
// Paths are `std::path::PathBuf`s; `normalize` resolves them lexically, never touching the filesystem.
//
// Windows case probes need narrowly isolated unsafe kernel32 FFI because stable
// std does not expose the full Windows file ID. File owns the metadata-only,
// final-reparse-point handles and retains them through identity comparison.
// Test-only FFI sets the case rule of an empty scratch directory, never global
// policy or privileges. Each unsafe call documents its ABI and buffer lifetime.

use std::path::PathBuf;

mod canonical_directory;
mod catalog_entry;
mod catalog_file;
mod configuration_directory;
mod create_and_load;
mod estate_backend;
mod estate_catalog_error;
mod estate_catalog_names;
mod estate_manifest;
mod estate_manifest_encryption;
mod estate_record;
mod estate_record_kind;
mod estate_selector;
mod file_identity;
mod lexical_directory_key;
mod locations;
mod lookup;
mod manifest;
mod mounted;
mod names_are_case_insensitive;
mod normalize;
mod open;
mod remove_manifest;
mod resolve;
mod save;
mod update;
mod write_atomically;

#[cfg(test)]
mod test_support;
#[cfg(test)]
mod remove_manifest_test_support;
#[cfg(test)]
mod open_and_load_tests;
#[cfg(test)]
mod registry_tests;
#[cfg(test)]
mod registered_selection_tests;
#[cfg(test)]
mod case_probe_tests;
#[cfg(test)]
mod manifest_tests;
#[cfg(test)]
mod mounted_tests;
#[cfg(test)]
mod remove_manifest_tests;
#[cfg(test)]
mod remove_manifest_bound_refusal_tests;
#[cfg(test)]
mod remove_manifest_bound_lexical_tests;
#[cfg(test)]
mod remove_manifest_bound_spelling_tests;

pub use estate_catalog_names::EstateCatalogNames;
pub use estate_record_kind::EstateRecordKind;
pub use estate_backend::EstateBackend;
pub use estate_record::EstateRecord;
pub use estate_manifest_encryption::EstateManifestEncryption;
pub use estate_manifest::EstateManifest;
pub use estate_catalog_error::EstateCatalogError;
pub use estate_selector::EstateSelector;
pub(crate) use normalize::normalize;
pub(crate) use catalog_file::CatalogFile;
pub(crate) use catalog_entry::CatalogEntry;

/// Manages `estatecatalog.json`: create, read, update and delete the
/// registry records of estates. The registry operations never touch an
/// estate's files; the manifest calls are the exception: `write_manifest`
/// writes an estate's `estate.json` and `remove_manifest` deletes it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct EstateCatalog {
    /// The default database location, read from the file. Absolute. Bare
    /// estate names resolve under it. Changed only by `move_default`.
    pub default_location: PathBuf,
    /// The registered estates. Index zero is the active estate.
    records: Vec<EstateRecord>,
    /// The stored `mounted` list: registered names in mount order, no
    /// repeats. It may name the current default (after an activate); the
    /// default is mounted whether or not it is listed, so `mounted()` puts it
    /// first and drops it from the rest.
    mounted_names: Vec<String>,
}
