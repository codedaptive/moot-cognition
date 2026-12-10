// preference_table_migration_error.rs: a refused preference table migration and its display text.

/// A refused preference table migration, with the text each variant displays.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum PreferenceTableMigrationError {
    /// The file exists and cannot be read.
    Unreadable,
    /// The file is not a well formed JSON object.
    NotAnObject,
    /// The file repeats a key.
    RepeatsAKey,
    /// A moved section is not a JSON object.
    SectionNotAnObject(String),
    /// A moved value is not a JSON string.
    NotAString(String),
    /// The file writer refused to remove the moved keys; its reason.
    Unwritten(String),
    /// The preferences table could not be read or written; the storage's reason.
    Storage(String),
}

impl std::fmt::Display for PreferenceTableMigrationError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Unreadable => f.write_str("config.json is unreadable"),
            Self::NotAnObject => f.write_str("config.json is not a well formed JSON object"),
            Self::RepeatsAKey => f.write_str("config.json repeats a key"),
            Self::SectionNotAnObject(section) => write!(f, "config.json {section} is not a JSON object"),
            Self::NotAString(key) => write!(f, "config.json {key} is not a string"),
            Self::Unwritten(reason) | Self::Storage(reason) => f.write_str(reason),
        }
    }
}

impl std::error::Error for PreferenceTableMigrationError {}
