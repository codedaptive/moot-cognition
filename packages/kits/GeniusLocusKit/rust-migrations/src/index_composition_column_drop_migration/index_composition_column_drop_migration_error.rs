//! Errors the 1.5 → 1.6 index-composition column-drop capsule raises.

/// Errors thrown by the index-composition column-drop migration capsule.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum IndexCompositionColumnDropMigrationError {
    /// The estate's storage backend could not be accessed.
    StorageUnavailable { reason: String },
    /// CorpusKit's checkpoint ladder could not be replayed or its ledger read.
    LadderFailed { reason: String },
    /// The estate-format stamp could not be written.
    StampFailed { reason: String },
}

impl std::fmt::Display for IndexCompositionColumnDropMigrationError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::StorageUnavailable { reason } => write!(
                f,
                "index-composition column-drop migration: storage unavailable — {reason}"
            ),
            Self::LadderFailed { reason } => write!(
                f,
                "index-composition column-drop migration: checkpoint ladder failed — {reason}"
            ),
            Self::StampFailed { reason } => write!(
                f,
                "index-composition column-drop migration: estate-format stamp failed — {reason}"
            ),
        }
    }
}

impl std::error::Error for IndexCompositionColumnDropMigrationError {}
