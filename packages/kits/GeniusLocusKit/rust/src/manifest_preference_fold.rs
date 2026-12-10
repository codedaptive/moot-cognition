//! The `mootx01 upgrade` step that carries an estate's settings out of its
//! manifest (`estate_meta`) into its preferences table (ruling J7 A): the keys
//! [`EstateSettingKeys`](crate::estate_preference_table::EstateSettingKeys) declares, which an older build stored as manifest rows
//! under the same key strings.
//!
//! 1. Read the manifest rows whose key is a setting (LocusKit
//!    `manifest_rows`). None: the step ends and writes nothing, not even the
//!    table.
//! 2. Copy each value byte for byte into the table, in one transaction, except
//!    a key the table already holds a row for (readable or not): that value
//!    was written by this build after it was installed, so it is the newer
//!    choice and is kept.
//! 3. Only after that transaction commits, remove every setting row from the
//!    manifest, in one transaction. A failure here leaves the rows in place
//!    and the next run carries them again (step 2 skips what it copied).
//!
//! A second run reads no setting rows and does nothing. The readers read the
//! table only; nothing reads these manifest rows after this step.
//!
//! SQLite estates: `mootx01 upgrade` runs it inside its preference step.
//! PostgreSQL is forward-only: the upgrade does not fold a PostgreSQL estate.

mod manifest_preference_fold_report;
mod run;

pub use manifest_preference_fold_report::ManifestPreferenceFoldReport;
pub use run::run;
