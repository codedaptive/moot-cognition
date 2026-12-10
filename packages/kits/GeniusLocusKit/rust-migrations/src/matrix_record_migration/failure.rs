// The storage error the matrix-records upgrade and the legacy decoder raise.

use persistence_kit::StorageError;

pub(super) fn failure(reason: impl ToString) -> StorageError {
    StorageError::BackendError {
        underlying: format!("matrix migration: {}", reason.to_string()),
    }
}
