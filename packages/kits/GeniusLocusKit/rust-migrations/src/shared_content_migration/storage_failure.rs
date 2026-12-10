// The storage-failure error, labelled with the migration state it happened in.

use super::{SharedContentMigrationError, SharedContentMigrationState};

pub(super) fn storage_failure(
    state: SharedContentMigrationState,
    e: impl std::fmt::Debug,
) -> SharedContentMigrationError {
    SharedContentMigrationError::StorageFailure {
        state,
        reason: format!("{e:?}"),
    }
}
