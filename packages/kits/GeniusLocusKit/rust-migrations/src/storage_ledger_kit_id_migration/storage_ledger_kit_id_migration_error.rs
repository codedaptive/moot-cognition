// The storage-ledger kit-id capsule's error and its Display text.

/// Errors thrown by the storage-ledger kit-id migration capsule.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum StorageLedgerKitIdMigrationError {
    /// The estate's storage backend could not be accessed.
    StorageUnavailable { reason: String },
    /// The ledger row for `kit_id` could not be read or moved.
    RenameFailed { kit_id: String, reason: String },
    /// The estate-format stamp could not be written.
    StampFailed { reason: String },
}

impl std::fmt::Display for StorageLedgerKitIdMigrationError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::StorageUnavailable { reason } => {
                write!(f, "storage-ledger kit-id migration: storage unavailable — {reason}")
            }
            Self::RenameFailed { kit_id, reason } => write!(
                f,
                "storage-ledger kit-id migration: ledger rename of {kit_id} failed — {reason}"
            ),
            Self::StampFailed { reason } => {
                write!(f, "storage-ledger kit-id migration: estate-format stamp failed — {reason}")
            }
        }
    }
}

impl std::error::Error for StorageLedgerKitIdMigrationError {}
