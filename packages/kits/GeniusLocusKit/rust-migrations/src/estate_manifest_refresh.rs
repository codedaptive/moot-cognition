// estate_manifest_refresh.rs — keeps an estate's manifest (`estate.json`)
// truthful after an open. Every process that opens an estate and runs the
// migration chain (mootx01 serve, drain, dream and upgrade; aria-mcp) calls
// this afterwards: a migration changes what is on disk, and the manifest
// must say so. Older estates that predate the manifest get one here too.
//
// The manifest is written through the catalog, the one place that spells estate
// files. `created` is preserved from an existing manifest and set to `now`
// only when there was none. A manifest that is present but refused by the
// catalog (an unknown key, a foreign name, a symbolic link among the estate
// files or as the estate directory itself) is never overwritten: the refusal
// is returned to the caller, because replacing the file would erase the
// evidence and reset `created`. Lives in
// the migrations crate because the chain whose result it records is defined
// here: a chain that returns `Ok` leaves the estate at
// `EstateFormatVersion::CURRENT`.
mod composite_schema_version;
mod declares_plaintext;
mod existing_manifest;
mod iso8601_utc;
mod refresh;
mod refresh_after_chain;
#[cfg(test)]
mod refresh_tests;

pub use composite_schema_version::composite_schema_version;
pub use declares_plaintext::declares_plaintext;
pub use iso8601_utc::iso8601_utc;
pub use refresh::refresh;
pub use refresh_after_chain::refresh_after_chain;
