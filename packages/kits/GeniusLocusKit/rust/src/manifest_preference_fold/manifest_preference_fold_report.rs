// manifest_preference_fold_report.rs: what one manifest preference fold run did.

/// What one run did. Both lists are sorted by key.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct ManifestPreferenceFoldReport {
    /// The setting keys the manifest held (and this run removed from it).
    pub found: Vec<String>,
    /// The keys this run wrote into the table: `found` less the keys the
    /// table already held.
    pub copied: Vec<String>,
}
