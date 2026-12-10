//! The 1.5 → 1.6 index-composition column-drop capsule's entry point on the coordinator.

use corpus_kit::index_state_store::CorpusIndexStateStore;
use genius_locus_kit::coordinator::EstateCoordinator;
use genius_locus_kit::estate_format::{EstateFormatStore, EstateFormatVersion};
use genius_locus_kit::handle::EstateHandle;
use std::sync::Arc;

use super::{IndexCompositionColumnDropMigrationError, IndexCompositionColumnDropMigrationReport};

/// Extension trait that adds the GLK 1.5 → 1.6 capsule to `EstateCoordinator`.
pub trait IndexCompositionColumnDropMigrationExt {
    /// Run the 1.5 → 1.6 index-composition column-drop migration: replay
    /// CorpusKit's checkpoint ladder (v4 drops
    /// `corpus_index_state.composition_policy`) on the estate storage, then
    /// stamp V1_6.
    ///
    /// Safe to call on any estate at V1_5 or later: the replay is a no-op once
    /// the column is gone and the stamp is a no-op when the estate is already
    /// at V1_6. Returns the checkpoint ledger version after the replay and
    /// the stamped format.
    fn run_index_composition_column_drop_migration(
        &self,
        handle: &EstateHandle,
        now_millis: i64,
    ) -> Result<IndexCompositionColumnDropMigrationReport, IndexCompositionColumnDropMigrationError>;
}

impl IndexCompositionColumnDropMigrationExt for EstateCoordinator {
    fn run_index_composition_column_drop_migration(
        &self,
        handle: &EstateHandle,
        now_millis: i64,
    ) -> Result<IndexCompositionColumnDropMigrationReport, IndexCompositionColumnDropMigrationError> {
        let storage = self.migration_storage(handle).ok_or_else(|| {
            IndexCompositionColumnDropMigrationError::StorageUnavailable {
                reason: "no storage registered for estate".to_string(),
            }
        })?;

        // Step 1: the checkpoint ladder to v4 (idempotent).
        let declaration = CorpusIndexStateStore::schema_declaration();
        storage
            .migrate(&declaration)
            .map_err(|e| IndexCompositionColumnDropMigrationError::LadderFailed {
                reason: format!("{e:?}"),
            })?;
        let checkpoint_schema_version = storage
            .current_schema_version_for(&declaration.kit_id)
            .map_err(|e| IndexCompositionColumnDropMigrationError::LadderFailed {
                reason: format!("checkpoint ledger read failed: {e:?}"),
            })?;

        // Step 2: advance the estate format to V1_6.
        EstateFormatStore::new(Arc::clone(&storage))
            .stamp(EstateFormatVersion::V1_6, now_millis)
            .map_err(|e| IndexCompositionColumnDropMigrationError::StampFailed {
                reason: format!("{e:?}"),
            })?;
        Ok(IndexCompositionColumnDropMigrationReport {
            checkpoint_schema_version,
            format: EstateFormatVersion::V1_6,
        })
    }
}
