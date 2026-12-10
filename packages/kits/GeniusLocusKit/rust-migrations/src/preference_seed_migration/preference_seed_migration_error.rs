// The preference-seed capsule's error and its Display text.

/// Errors thrown by the preference-seed migration capsule.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum PreferenceSeedMigrationError {
    /// The estate's storage backend could not be accessed.
    StorageUnavailable { reason: String },
    /// A preference could not be written.
    SettingWriteFailed { reason: String },
    /// The `recall_ratings` table could not be created.
    TableCreateFailed { reason: String },
    /// The estate-format stamp could not be written.
    StampFailed { reason: String },
}

impl std::fmt::Display for PreferenceSeedMigrationError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::StorageUnavailable { reason } => write!(
                f,
                "preference-seed migration: storage unavailable — {reason}"
            ),
            Self::SettingWriteFailed { reason } => write!(
                f,
                "preference-seed migration: setting write failed — {reason}"
            ),
            Self::TableCreateFailed { reason } => write!(
                f,
                "preference-seed migration: recall_ratings table create failed — {reason}"
            ),
            Self::StampFailed { reason } => write!(
                f,
                "preference-seed migration: estate-format stamp failed — {reason}"
            ),
        }
    }
}

impl std::error::Error for PreferenceSeedMigrationError {}
