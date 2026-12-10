// The whole-record float vacuum capsule's error and its Display text.

/// Errors thrown by the whole-record float vacuum migration capsule.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum WholeRecordFloatVacuumMigrationError {
    /// The estate's storage backend could not be accessed.
    StorageUnavailable { reason: String },
    /// The float or graph rows could not be deleted or the sidecar rebuilt.
    VacuumFailed { reason: String },
    /// The representation claim on vector_index 1 could not be released.
    ClaimReleaseFailed { reason: String },
    /// The estate-format stamp could not be written.
    StampFailed { reason: String },
}

impl std::fmt::Display for WholeRecordFloatVacuumMigrationError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::StorageUnavailable { reason } => write!(
                f,
                "whole-record float vacuum migration: storage unavailable — {reason}"
            ),
            Self::VacuumFailed { reason } => {
                write!(f, "whole-record float vacuum migration: vacuum failed — {reason}")
            }
            Self::ClaimReleaseFailed { reason } => write!(
                f,
                "whole-record float vacuum migration: claim release failed — {reason}"
            ),
            Self::StampFailed { reason } => write!(
                f,
                "whole-record float vacuum migration: estate-format stamp failed — {reason}"
            ),
        }
    }
}

impl std::error::Error for WholeRecordFloatVacuumMigrationError {}
