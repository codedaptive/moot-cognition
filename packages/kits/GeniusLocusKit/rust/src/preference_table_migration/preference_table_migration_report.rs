// preference_table_migration_report.rs: what one preference table migration run did.

use crate::estate_preference_table::EstatePreferenceRow;

/// What one run did.
#[derive(Clone, Debug, PartialEq, Eq, Default)]
pub struct PreferenceTableMigrationReport {
    /// The moved rows the file held, in `MOVED_FROM_SETTINGS` order.
    pub found: Vec<EstatePreferenceRow>,
    /// The rows this run wrote into the table.
    pub copied: Vec<EstatePreferenceRow>,
    /// Whether the moved keys were removed from the file.
    pub removed_from_settings: bool,
}
