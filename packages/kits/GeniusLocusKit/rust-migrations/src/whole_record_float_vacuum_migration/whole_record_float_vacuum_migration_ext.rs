// The whole-record float vacuum capsule's entry point on the coordinator.

use corpus_kit::CLAIMS_CONSUMER;
use genius_locus_kit::coordinator::EstateCoordinator;
use genius_locus_kit::estate_format::{EstateFormatStore, EstateFormatVersion};
use genius_locus_kit::handle::EstateHandle;
use std::sync::Arc;
use synapsekit::{VectorRepresentationClaims, VectorStore};

use super::{WholeRecordFloatVacuumMigrationError, WholeRecordFloatVacuumMigrationReport};

/// Extension trait that adds the GLK 1.6 → 1.7 capsule to `EstateCoordinator`.
pub trait WholeRecordFloatVacuumMigrationExt {
    /// Run the 1.6 → 1.7 whole-record float vacuum migration: delete the
    /// whole-record float rows (`vectors` kind 1) and the `hnsw_graph` rows,
    /// rebuild the binary sidecar from the surviving rows, release the
    /// corpus-kit claims on vector_index 1, then stamp V1_7.
    ///
    /// Safe to call on any estate at V1_6 or later: a vacuumed estate deletes
    /// nothing and the stamp is a no-op at V1_7. Returns the row and claim
    /// counts and the stamped format.
    fn run_whole_record_float_vacuum_migration(
        &self,
        handle: &EstateHandle,
        now_millis: i64,
    ) -> Result<WholeRecordFloatVacuumMigrationReport, WholeRecordFloatVacuumMigrationError>;
}

impl WholeRecordFloatVacuumMigrationExt for EstateCoordinator {
    fn run_whole_record_float_vacuum_migration(
        &self,
        handle: &EstateHandle,
        now_millis: i64,
    ) -> Result<WholeRecordFloatVacuumMigrationReport, WholeRecordFloatVacuumMigrationError> {
        let storage = self.migration_storage(handle).ok_or_else(|| {
            WholeRecordFloatVacuumMigrationError::StorageUnavailable {
                reason: "no storage registered for estate".to_string(),
            }
        })?;

        {
            // The audition build: an estate provisioned with a whole-record
            // provider keeps its float rows. The span encoder is a rerank
            // stage, never a whole-record provider, so "encoder" vacuums like
            // the default ensemble does.
            if let Ok(Some(provisioned)) = self.provisioned_embedding_provider(handle) {
                if !provisioned.is_empty()
                    && provisioned != EstateCoordinator::ENCODER_PROVIDER_ID
                {
                    EstateFormatStore::new(Arc::clone(&storage))
                        .stamp(EstateFormatVersion::V1_7, now_millis)
                        .map_err(|e| WholeRecordFloatVacuumMigrationError::StampFailed {
                            reason: format!("{e:?}"),
                        })?;
                    return Ok(WholeRecordFloatVacuumMigrationReport {
                        float_rows: 0,
                        graph_rows: 0,
                        claims_released: 0,
                        vacuumed: false,
                        format: EstateFormatVersion::V1_7,
                    });
                }
            }
        }

        // Step 1: the rows and the sidecar. The store is the estate storage's
        // one VectorStore (SYNAPSEKIT_SPEC § 11), looked up with `shared_for`
        // on the storage object the coordinator registered for this estate,
        // with the conventional sidecar path so the rebuild rewrites the file
        // `serve` will load. A live store on that storage opened with a
        // different sidecar refuses the lookup and the capsule fails with
        // `VacuumFailed` before any row is deleted. Both SynapseKit
        // declarations are brought to their current ladder position first
        // (SYNAPSEKIT_SPEC I-10: the ledger preparation before every
        // migrate), so an estate that never registered the vector tier or the
        // claims ledger gains the tables empty rather than failing the delete.
        let vacuum_err = |e: String| WholeRecordFloatVacuumMigrationError::VacuumFailed { reason: e };
        VectorStore::prepare_schema_ledger(storage.as_ref()).map_err(|e| vacuum_err(format!("{e:?}")))?;
        storage
            .migrate(&VectorStore::schema_declaration())
            .map_err(|e| vacuum_err(format!("{e:?}")))?;
        VectorRepresentationClaims::prepare_schema_ledger(storage.as_ref())
            .map_err(|e| vacuum_err(format!("{e:?}")))?;
        storage
            .migrate(&VectorRepresentationClaims::schema_declaration())
            .map_err(|e| vacuum_err(format!("{e:?}")))?;
        let vectors = VectorStore::shared_for(
            Arc::clone(&storage),
            VectorStore::default_sidecar_path(&storage),
        )
        .map_err(|e| vacuum_err(format!("{e:?}")))?;
        let (float_rows, graph_rows) = vectors
            .reclaim_whole_record_float_rows()
            .map_err(|e| WholeRecordFloatVacuumMigrationError::VacuumFailed {
                reason: format!("{e:?}"),
            })?;

        // Step 2: the representation claim on the float lane.
        let claims = VectorRepresentationClaims::new(Arc::clone(&storage));
        let mut claims_released = 0usize;
        let held = claims.claims(CLAIMS_CONSUMER).map_err(|e| {
            WholeRecordFloatVacuumMigrationError::ClaimReleaseFailed {
                reason: format!("{e:?}"),
            }
        })?;
        for key in held.iter().filter(|key| key.vector_index == 1) {
            claims.release_claim(CLAIMS_CONSUMER, key).map_err(|e| {
                WholeRecordFloatVacuumMigrationError::ClaimReleaseFailed {
                    reason: format!("{e:?}"),
                }
            })?;
            claims_released += 1;
        }

        EstateFormatStore::new(Arc::clone(&storage))
            .stamp(EstateFormatVersion::V1_7, now_millis)
            .map_err(|e| WholeRecordFloatVacuumMigrationError::StampFailed {
                reason: format!("{e:?}"),
            })?;
        Ok(WholeRecordFloatVacuumMigrationReport {
            float_rows,
            graph_rows,
            claims_released,
            vacuumed: true,
            format: EstateFormatVersion::V1_7,
        })
    }
}
