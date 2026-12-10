//! Errors the 1.7 → 1.8 fact-extraction-setting capsule raises.

/// Errors thrown by the fact-extraction-setting migration capsule.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum FactExtractionSettingMigrationError {
    /// The estate's storage backend could not be accessed.
    StorageUnavailable { reason: String },
    /// The setting could not be written.
    SettingWriteFailed { reason: String },
    /// The estate-format stamp could not be written.
    StampFailed { reason: String },
}

impl std::fmt::Display for FactExtractionSettingMigrationError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::StorageUnavailable { reason } => write!(
                f,
                "fact-extraction-setting migration: storage unavailable — {reason}"
            ),
            Self::SettingWriteFailed { reason } => write!(
                f,
                "fact-extraction-setting migration: setting write failed — {reason}"
            ),
            Self::StampFailed { reason } => write!(
                f,
                "fact-extraction-setting migration: estate-format stamp failed — {reason}"
            ),
        }
    }
}

impl std::error::Error for FactExtractionSettingMigrationError {}
