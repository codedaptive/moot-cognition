//! The `mootx01 upgrade` step that moves an estate's preferences out of the
//! settings `config.json` into its preferences table (Bob R1):
//! `recall.effort`, `recall.candidate_pick`, `fact_extraction.judge` and
//! `fact_extraction.threshold_mode` (`EstatePreferenceRow::MOVED_FROM_SETTINGS`).
//!
//! 1. The file is read with the readers' rules: well formed
//!    (`json_is_well_formed`), parsed, no repeated key, an object, each moved
//!    section an object, each moved value a string. Anything else refuses the
//!    step and changes nothing (neither the table nor the file).
//! 2. Once per estate: each moved value is copied exactly into a row the table
//!    does not already hold, with the import marker
//!    (`EstatePreferenceTable::import_settings`), in one transaction. A row
//!    the table holds is kept (a value set before the upgrade). An estate that
//!    holds the marker (imported before, or provisioned after the move) takes
//!    nothing, so a row cleared after the import stays cleared, and a new
//!    estate never takes stale values the shared file still keeps for an
//!    estate not yet upgraded.
//! 3. Only after that transaction commits, and only when the caller says no
//!    other estate still reads this file's values (`may_remove_from_settings`),
//!    are the moved keys removed from the file, through
//!    `moot_product_identity::settings::remove_values`.
//!
//! The host imports every other registered estate that shares the file in the
//! same run (`import_into`) before it lets the keys go. A second run copies
//! nothing and finds nothing left to remove: a no-op.
//! Nothing reads the moved keys from the file after this step; a file that
//! still holds them (another registered estate not yet upgraded) holds them
//! only for that estate's upgrade to copy.

mod import_into;
mod moved_values;
mod preference_table_migration_error;
mod preference_table_migration_report;
mod run;

pub use import_into::import_into;
pub use moved_values::moved_values;
pub use preference_table_migration_error::PreferenceTableMigrationError;
pub use preference_table_migration_report::PreferenceTableMigrationReport;
pub use run::run;
