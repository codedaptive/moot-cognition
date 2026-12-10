// What a successful migration chain run hands back.

/// What a successful `run_migration_chain` or `run_offline_migration_chain`
/// hands back, so `mootx01 upgrade` can tell the owner what it could not
/// carry forward.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct MigrationChainReport {
    /// Ids of the grant rows the 1.16 -> 1.17 grant wire-form hop left
    /// untouched (`GrantWireFormMigrationReport::unreadable_ids`). Those
    /// grants stay refused at read, so they fail closed, and the owner must
    /// re-issue them. Empty when the hop did not run (a fresh, current or
    /// refused estate) or when every row converted.
    pub grant_unreadable_ids: Vec<String>,
}
