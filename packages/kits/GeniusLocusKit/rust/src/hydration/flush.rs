// hydration/flush.rs — flushes an in-memory storage into a durable storage under the
// composite schema.

use persistence_kit::{replication, replication::{ReplicationCursor, ReplicationError}, storage::Storage};
use super::composite_schema;
/// Flush an in-memory storage into a durable storage.
///
/// Opens both backends with the composite GLK schema before calling
/// `replication::flush` so the schema gate passes. For the in-memory backend
/// this is idempotent if it was already opened at the composite version. For
/// the durable backend (SQLite) this writes the composite version to the
/// migrations table without altering existing data tables.
pub fn flush(
    in_memory: &dyn Storage,
    durable: &dyn Storage,
) -> Result<ReplicationCursor, ReplicationError> {
    let schema = composite_schema();
    // Open both sides with composite schema so gate passes on both.
    in_memory
        .open(&schema)
        .map_err(|e| ReplicationError::StorageFailure { detail: e.to_string() })?;
    durable
        .open(&schema)
        .map_err(|e| ReplicationError::StorageFailure { detail: e.to_string() })?;
    replication::flush(in_memory, durable, &schema)
}
