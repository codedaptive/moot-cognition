// The coordinator's implementation of the shared-content migration, with the
// circuit-breaker constants and the fault seam only it reads. Held whole past 150
// lines: one trait impl is one block, and `run_shared_content_migration` is one function.

use corpus_kit::content::CorpusContentSource;
use corpus_kit::corpus_provider_counts_store::CorpusProviderCountsStore;
use corpus_kit::{
    BasisStore, CorpusContentConfiguration, CorpusContentEngine, CorpusIndexStateStore,
    CorpusIndexUnitPolicy, CorpusOperatingMode, EmbeddingModelConfig,
};
use genius_locus_kit::coordinator::{EstateCoordinator, GeniusLocusKitError};
use genius_locus_kit::estate_format::{EstateFormatStore, EstateFormatVersion};
use genius_locus_kit::handle::EstateHandle;
use genius_locus_kit::intake::LocusDrawerContentSource;
use persistence_kit::Storage;
use std::collections::{BTreeMap, BTreeSet};
use std::sync::Arc;
use synapsekit::{VectorExactKey, VectorRepresentationClaims, VectorStore};

use super::clear_legacy_removed_sources::clear_legacy_removed_sources;
use super::legacy_inventory::{legacy_chunk_ids, legacy_source_ids, legacy_vector_keys};
use super::protected_baseline::protected_baseline;
use super::rebuild_resume_index::rebuild_resume_index;
use super::report_for::report_for;
use super::retirement_declaration::retirement_declaration;
use super::stamp_hop_target_if_below::stamp_hop_target_if_below;
use super::state_token::state_token;
use super::verify::verify;
use super::{
    detect_legacy_layout, CircuitBreakerState, SharedContentMigrationError, SharedContentMigrationExt,
    SharedContentMigrationRecord, SharedContentMigrationReport, SharedContentMigrationState,
    SharedContentMigrationStore, SharedContentReclaimStatus, SharedContentTrainingCapacity,
};

/// Number of consecutive identical failures required to park the migration.
const CIRCUIT_BREAKER_THRESHOLD: usize = 3;

/// Migration implementation version token. Update when a code change is
/// expected to resolve a class of parked failures; a mismatch between the
/// stored token and this constant causes an auto-clear on the next run.
///
/// **Bump this in the same commit as any change to migration behavior.** A
/// token that does not move with the code it describes withholds the fix from
/// every estate already parked under the old token.
const MIGRATION_VERSION: &str = "mxe-bb-4";

fn check_shared_content_fault(
    coordinator: &mut EstateCoordinator,
    after: SharedContentMigrationState,
) -> Result<(), SharedContentMigrationError> {
    if coordinator.migration_fault_token() == Some(state_token(after)) {
        coordinator.set_migration_fault_token(None);
        return Err(SharedContentMigrationError::InjectedFault { after });
    }
    Ok(())
}

impl SharedContentMigrationExt for EstateCoordinator {
    /// Install the fault-injection seam (test-only; single-use).
    fn set_shared_content_fault(&mut self, state: Option<SharedContentMigrationState>) {
        self.set_migration_fault_token(state.map(|value| state_token(value).to_string()));
    }

    /// Whether the estate's Corpus lane must stay DARK (legacy lane present
    /// and the migration has not reached `Verified`).
    fn shared_content_lane_must_stay_dark(
        storage: &Arc<dyn Storage>,
        wired_fingerprint: Option<&str>,
    ) -> bool {
        if storage
            .migrate(&SharedContentMigrationStore::schema_declaration())
            .is_err()
        {
            return true;
        }
        match SharedContentMigrationStore::new(Arc::clone(storage)).load() {
            Ok(Some(record)) => {
                // Any persisted record short of `verified` keeps the lane
                // dark — including post-retirement states where the legacy
                // tables are already gone and structural detection alone
                // would light a partially rebuilt lane.
                if record.state < SharedContentMigrationState::Verified {
                    return true;
                }
                if let Some(wired) = wired_fingerprint {
                    if record.ensemble_fingerprint.as_deref() != Some(wired) {
                        return true;
                    }
                }
                false
            }
            Ok(None) => match EstateFormatStore::new(Arc::clone(storage)).read_if_present() {
                Ok(Some(EstateFormatVersion::CURRENT)) => false,
                Ok(_) => match detect_legacy_layout(storage) {
                    Ok(layout) => layout.is_some(),
                    Err(_) => true,
                },
                Err(_) => true,
            },
            Err(_) => true,
        }
    }

    /// The migration record's current state (None when no record exists).
    fn shared_content_migration_state(
        &self,
        handle: &EstateHandle,
    ) -> Option<SharedContentMigrationState> {
        let storage = self.migration_storage(handle)?;
        SharedContentMigrationStore::new(Arc::clone(&storage))
            .load()
            .ok()
            .flatten()
            .map(|r| r.state)
    }

    /// Run the physical reclamation and mark the reclaim outcome. Idempotent: a
    /// record not in `ReclaimPending` returns Ok(None) without touching storage.
    ///
    /// The reclamation itself is the PersistenceKit maintenance pass (WAL
    /// checkpoint + VACUUM on SQLite) via `Storage::perform_maintenance` —
    /// call during a maintenance window; the pass requires quiescence and
    /// enough free disk for the live-page rewrite, and a failure leaves the
    /// record at `ReclaimPending` for retry. Backends whose maintenance is
    /// a no-op (in-memory, PostgreSQL) complete with their no-op report —
    /// the record still flips to `Complete`.
    fn complete_shared_content_reclaim(
        &self,
        handle: &EstateHandle,
        now_millis: i64,
    ) -> Result<Option<persistence_kit::maintenance::MaintenanceReport>, SharedContentMigrationError>
    {
        let Some(storage) = self.migration_storage(handle) else {
            return Ok(None);
        };
        let store = SharedContentMigrationStore::new(Arc::clone(&storage));
        let Some(mut record) = store.load()? else {
            return Ok(None);
        };
        if record.state != SharedContentMigrationState::ReclaimPending {
            return Ok(None);
        }
        // Remove the row-level inventories BEFORE physical maintenance. Saving
        // this compact ReclaimPending record first lets the VACUUM reclaim the
        // freed audit pages. Trimming after the VACUUM would leave about 60 MB of
        // freelist in the estate. A crash here is safe: verification is already
        // complete and the next call simply retries maintenance.
        if record.legacy_chunk_count.is_none() {
            record.legacy_chunk_count = Some(record.legacy_chunk_ids.len());
        }
        if record.legacy_vector_key_count.is_none() {
            record.legacy_vector_key_count = Some(record.legacy_vector_keys.len());
        }
        record.legacy_chunk_ids = vec![];
        record.legacy_vector_keys = vec![];
        record.protected_baseline = BTreeMap::new();
        store.save(&record, now_millis)?;
        let report = storage.perform_maintenance(None, None).map_err(|e| {
            SharedContentMigrationError::StorageFailure {
                state: SharedContentMigrationState::ReclaimPending,
                reason: e.to_string(),
            }
        })?;
        record.reclaimed_bytes = Some(report.reclaimed_bytes);
        record.state = SharedContentMigrationState::Complete;
        store.save(&record, now_millis)?;
        Ok(Some(report))
    }

    /// Migration/reclaim status for the estate status/admin surface: the
    /// persisted state and estimates plus the LIVE reclaimable-bytes figure
    /// from the storage maintenance surface. Read-only; safe to poll.
    fn shared_content_reclaim_status(&self, handle: &EstateHandle) -> SharedContentReclaimStatus {
        let Some(storage) = self.migration_storage(handle) else {
            return SharedContentReclaimStatus {
                state: None,
                estimated_reclaimable_bytes: None,
                reclaimed_bytes: None,
                live_reclaimable_bytes: None,
            };
        };
        let record = SharedContentMigrationStore::new(Arc::clone(&storage))
            .load()
            .ok()
            .flatten();
        let live = storage.estimated_reclaimable_bytes().ok();
        SharedContentReclaimStatus {
            state: record.as_ref().map(|r| r.state),
            estimated_reclaimable_bytes: record
                .as_ref()
                .and_then(|r| r.estimated_reclaimable_bytes),
            reclaimed_bytes: record.as_ref().and_then(|r| r.reclaimed_bytes),
            live_reclaimable_bytes: live,
        }
    }

    /// Run (or resume) the shared-content migration. Idempotent and
    /// resumable from the persisted state.
    fn run_shared_content_migration(
        &mut self,
        handle: &EstateHandle,
        now_millis: i64,
        models: Vec<EmbeddingModelConfig>,
    ) -> Result<SharedContentMigrationReport, SharedContentMigrationError> {
        let wired_fingerprint = CorpusContentEngine::configuration_fingerprint_for(
            CorpusOperatingMode::Attached,
            &models,
        );
        let storage =
            self.migration_storage(handle)
                .ok_or(SharedContentMigrationError::StorageFailure {
                    state: SharedContentMigrationState::Discovered,
                    reason: "no storage registered for estate".to_string(),
                })?;
        let estate = self
            .estate_for(handle)
            .map_err(
                |e: GeniusLocusKitError| SharedContentMigrationError::StorageFailure {
                    state: SharedContentMigrationState::Discovered,
                    reason: format!("{e:?}"),
                },
            )?
            .clone();
        let found_format = EstateFormatStore::new(Arc::clone(&storage))
            .read_if_present()
            .map_err(|error| SharedContentMigrationError::StorageFailure {
                state: SharedContentMigrationState::Discovered,
                reason: format!("estate-format read: {error:?}"),
            })?;
        if let Some(found) = found_format {
            if found > EstateFormatVersion::CURRENT {
                return Err(SharedContentMigrationError::UnsupportedFuture {
                    found,
                    current: EstateFormatVersion::CURRENT,
                });
            }
            if found < EstateFormatVersion::V1_0 {
                return Err(SharedContentMigrationError::BelowCompiledFloor {
                    found,
                    floor: EstateFormatVersion::V1_0,
                });
            }
        }
        let source = LocusDrawerContentSource::new(estate);
        storage
            .migrate(&SharedContentMigrationStore::schema_declaration())
            .map_err(|e| SharedContentMigrationError::StorageFailure {
                state: SharedContentMigrationState::Discovered,
                reason: format!("{e:?}"),
            })?;
        let store = SharedContentMigrationStore::new(Arc::clone(&storage));

        let mut record = match store.load()? {
            Some(existing) => existing,
            None => {
                if found_format == Some(EstateFormatVersion::CURRENT) {
                    return Ok(report_for(&SharedContentMigrationRecord {
                        state: SharedContentMigrationState::Complete,
                        detected_layout: "current".to_string(),
                        legacy_chunk_ids: vec![],
                        legacy_vector_keys: vec![],
                        protected_baseline: BTreeMap::new(),
                        rebuild_cursor: None,
                        rebuilt_content_count: 0,
                        estimated_reclaimable_bytes: None,
                        reclaimed_bytes: None,
                        legacy_chunk_count: None,
                        legacy_vector_key_count: None,
                        ensemble_fingerprint: Some(wired_fingerprint.clone()),
                        provider_generations: None,
                        circuit_breaker: None,
                    }));
                }
                let layout = detect_legacy_layout(&storage)?;
                let record = SharedContentMigrationRecord {
                    state: SharedContentMigrationState::Discovered,
                    detected_layout: layout.clone().unwrap_or_else(|| "fresh".to_string()),
                    legacy_chunk_ids: vec![],
                    legacy_vector_keys: vec![],
                    protected_baseline: BTreeMap::new(),
                    rebuild_cursor: None,
                    rebuilt_content_count: 0,
                    estimated_reclaimable_bytes: None,
                    reclaimed_bytes: None,
                    legacy_chunk_count: None,
                    legacy_vector_key_count: None,
                    ensemble_fingerprint: None,
                    provider_generations: None,
                    circuit_breaker: None,
                };
                if layout.is_none() {
                    // Fresh estate: no historical migration bookkeeping is
                    // created. The format stamp moves only when this hop is
                    // its target (see `stamp_hop_target_if_below`).
                    stamp_hop_target_if_below(
                        &storage,
                        found_format,
                        now_millis,
                        SharedContentMigrationState::Discovered,
                    )?;
                    let mut complete = record;
                    complete.state = SharedContentMigrationState::Complete;
                    complete.ensemble_fingerprint = Some(wired_fingerprint.clone());
                    return Ok(report_for(&complete));
                }
                store.save(&record, now_millis)?;
                check_shared_content_fault(self, record.state)?;
                record
            }
        };
        // Circuit-breaker: refuse to run if parked under the current version.
        // If the migration implementation version has changed (a code update),
        // auto-clear the park and give the new code a fresh attempt.
        if let Some(ref cb) = record.circuit_breaker {
            if cb.parked_at.is_some() {
                if cb.parked_under_migration_version.as_deref() == Some(MIGRATION_VERSION) {
                    return Err(SharedContentMigrationError::MigrationParked {
                        at_state: cb.last_failure_state.unwrap_or(record.state),
                        failure_count: cb.failure_count,
                        error: cb
                            .last_failure_error
                            .clone()
                            .unwrap_or_else(|| "(unknown)".to_string()),
                        parked_at: cb.parked_at.clone().unwrap_or_default(),
                    });
                }
                // Version changed — auto-clear the park and continue.
                eprintln!(
                    "shared-content migration auto-clearing park (version changed from {:?} to {})",
                    cb.parked_under_migration_version, MIGRATION_VERSION
                );
                record.circuit_breaker = None;
                store.save(&record, now_millis)?;
            }
        }

        if record.state == SharedContentMigrationState::Complete {
            if record.ensemble_fingerprint.as_deref() == Some(wired_fingerprint.as_str()) {
                stamp_hop_target_if_below(
                    &storage,
                    found_format,
                    now_millis,
                    SharedContentMigrationState::Complete,
                )?;
                return Ok(report_for(&record));
            }
            // Follow-on ENSEMBLE UPGRADE: the completed record's recorded
            // configuration differs from the wired one. The structural
            // rebuild is intact; re-enter at the provider phases — train
            // what is missing, backfill only absent coverage, re-verify,
            // and restamp the fingerprint.
            eprintln!(
                "shared-content upgrade: recorded ensemble {:?} != wired {wired_fingerprint} — entering provider upgrade",
                record.ensemble_fingerprint
            );
            record.state = SharedContentMigrationState::DrawerIndexRebuilt;
            store.save(&record, now_millis)?;
        }

        // Compute the trainable-provider flag before `models` moves into
        // `models_opt`, so the closure below captures it by copy. The canonical
        // `is_trainable` check is used instead of listing non-trainable variants,
        // so a new fixed-weight provider needs no edit here.
        let has_trainable_provider = models.iter().any(|model| model.is_trainable());
        // Circuit-breaker wrapper: the immediately-invoked closure captures all
        // shared state by reference / mutable borrow; `?` inside returns from
        // the closure, not the outer function.  After the call the match handles
        // success (reset CB state) and failure (increment / park CB state) in
        // one place, preventing moot-mgr from respawning into the same fatal
        // error at 100 % CPU.  `models_opt` uses Option::take() so the closure
        // does not need to be `move`, which preserves access to `record` and
        // `store` in the match arms after the closure drops.
        let mut models_opt = Some(models);
        let result: Result<SharedContentMigrationReport, SharedContentMigrationError> = (|| {
        if record.state < SharedContentMigrationState::CanonicalValidated {
            let source_ids = legacy_source_ids(&storage)?;
            let mut orphans: Vec<String> = Vec::new();
            for id in &source_ids {
                let resolved =
                    source
                        .record(id)
                        .map_err(|e| SharedContentMigrationError::StorageFailure {
                            state: SharedContentMigrationState::CanonicalValidated,
                            reason: format!("{e:?}"),
                        })?;
                if resolved.is_none() {
                    orphans.push(id.clone());
                }
            }
            if !orphans.is_empty() {
                orphans.sort();
                return Err(SharedContentMigrationError::OrphanedLegacySources {
                    ids: orphans,
                    state: SharedContentMigrationState::CanonicalValidated,
                });
            }
            record.state = SharedContentMigrationState::CanonicalValidated;
            store.save(&record, now_millis)?;
            check_shared_content_fault(self, record.state)?;
        }

        if record.state < SharedContentMigrationState::LegacyInventoryCaptured {
            let chunk_ids = legacy_chunk_ids(&storage)?;
            let chunk_set: BTreeSet<String> = chunk_ids.iter().cloned().collect();
            record.legacy_vector_keys = legacy_vector_keys(&storage, &chunk_set)?;
            record.legacy_chunk_ids = chunk_ids;
            record.protected_baseline = protected_baseline(
                &storage,
                &record.legacy_vector_keys.iter().cloned().collect(),
            )?;
            record.state = SharedContentMigrationState::LegacyInventoryCaptured;
            store.save(&record, now_millis)?;
            check_shared_content_fault(self, record.state)?;
        }

        // Refuse only before the first destructive transition. Once an estate
        // has crossed that boundary it must be allowed to resume to completion.
        // `has_trainable_provider` was computed before the closure from `models`
        // and captured by copy; `models_opt` carries the original Vec for the
        // CorpusContentEngine::open call further below.
        if record.state == SharedContentMigrationState::LegacyInventoryCaptured
            && has_trainable_provider
        {
            let content_count = source
                .active_content_ids()
                .map_err(|error| SharedContentMigrationError::StorageFailure {
                    state: SharedContentMigrationState::LegacyInventoryCaptured,
                    reason: format!("capacity content census: {error:?}"),
                })?
                .len();
            SharedContentTrainingCapacity::require(content_count)?;
        }

        // 4. legacyDerivedCleared — exact-key vector deletes + wholesale
        //    clears on corpus-exclusive tables.
        if record.state < SharedContentMigrationState::LegacyDerivedCleared {
            // The deletes go through the storage's one VectorStore
            // (SYNAPSEKIT_SPEC § 11), keyed on the storage object the
            // coordinator registered for this estate, so a store another
            // opener already holds on that storage sees them. A live store
            // opened with a different sidecar refuses the lookup, and the
            // migration stops before anything is deleted.
            let vector_store = VectorStore::shared_for(
                Arc::clone(&storage),
                VectorStore::default_sidecar_path(&storage),
            )
            .map_err(|e| SharedContentMigrationError::StorageFailure {
                state: record.state,
                reason: format!("shared VectorStore lookup: {e:?}"),
            })?;
            let mut exact: Vec<VectorExactKey> = Vec::new();
            for encoded in &record.legacy_vector_keys {
                let parts: Vec<&str> = encoded.split('|').collect();
                if parts.len() == 3 {
                    if let Ok(index) = parts[1].parse::<u32>() {
                        exact.push(VectorExactKey::new(parts[0], index, parts[2]));
                    }
                }
            }
            vector_store.delete_vectors(&exact).map_err(|e| {
                SharedContentMigrationError::StorageFailure {
                    state: SharedContentMigrationState::LegacyDerivedCleared,
                    reason: format!("{e:?}"),
                }
            })?;
            // The Corpus's BM25 postings are estate tables written through the
            // storage; clear them through the inverted-index handle over it.
            let clear_failure =
                |operation: &str, error: String| SharedContentMigrationError::StorageFailure {
                    state: SharedContentMigrationState::LegacyDerivedCleared,
                    reason: format!("{operation}: {error}"),
                };
            let iix = corpus_kit::InvertedIndexStore::open_for_storage(&storage)
                .map_err(|error| clear_failure("open inverted index", format!("{error:?}")))?;
            iix.clear_all()
                .map_err(|error| clear_failure("clear inverted index", format!("{error:?}")))?;
            storage
                .migrate(&BasisStore::schema_declaration())
                .map_err(|error| clear_failure("open basis schema", format!("{error:?}")))?;
            BasisStore::new(Arc::clone(&storage))
                .delete_all()
                .map_err(|error| clear_failure("clear provider bases", format!("{error:?}")))?;
            storage
                .migrate(&CorpusProviderCountsStore::schema_declaration())
                .map_err(|error| clear_failure("open counts schema", format!("{error:?}")))?;
            CorpusProviderCountsStore::new(Arc::clone(&storage))
                .delete_all()
                .map_err(|error| clear_failure("clear provider counts", format!("{error:?}")))?;
            storage
                .migrate(&CorpusIndexStateStore::schema_declaration())
                .map_err(|error| clear_failure("open index-state schema", format!("{error:?}")))?;
            CorpusIndexStateStore::new(Arc::clone(&storage))
                .clear_all()
                .map_err(|error| clear_failure("clear index state", format!("{error:?}")))?;
            record.state = SharedContentMigrationState::LegacyDerivedCleared;
            store.save(&record, now_millis)?;
            check_shared_content_fault(self, record.state)?;
        }

        // 5. legacySchemaRetired — clear removed-source rows, retaining their
        //    owner table, then drop copied content tables and install the attached profile.
        if record.state < SharedContentMigrationState::LegacySchemaRetired {
            clear_legacy_removed_sources(&storage, record.state)?;
            storage.migrate(&retirement_declaration()).map_err(|e| {
                SharedContentMigrationError::StorageFailure {
                    state: SharedContentMigrationState::LegacySchemaRetired,
                    reason: format!("{e:?}"),
                }
            })?;
            storage
                .migrate(&corpus_kit::attached_declaration())
                .map_err(|error| SharedContentMigrationError::StorageFailure {
                    state: SharedContentMigrationState::LegacySchemaRetired,
                    reason: format!("install attached Corpus schema: {error:?}"),
                })?;
            storage
                .migrate(&VectorRepresentationClaims::schema_declaration())
                .map_err(|error| SharedContentMigrationError::StorageFailure {
                    state: SharedContentMigrationState::LegacySchemaRetired,
                    reason: format!("install representation-claims schema: {error:?}"),
                })?;
            record.state = SharedContentMigrationState::LegacySchemaRetired;
            store.save(&record, now_millis)?;
            check_shared_content_fault(self, record.state)?;
        }

        // The migration engine over the WIRED configuration (never a
        // hardcoded model set). Constructed AFTER schema retirement — an
        // earlier construction would load the legacy bases and mask the
        // untrained state — and reused by every provider phase. The
        // registered attached engine is reused when present.
        let engine: Option<Arc<CorpusContentEngine>> =
            if record.state < SharedContentMigrationState::Verified {
                let built = match self.migration_registered_corpus(handle) {
                    Some(registered) => registered,
                    None => Arc::new(
                        CorpusContentEngine::open(
                            Arc::clone(&storage),
                            CorpusContentConfiguration::new(
                                CorpusOperatingMode::Attached,
                                CorpusIndexUnitPolicy::WholeContent,
                            )
                            .map_err(|e| {
                                SharedContentMigrationError::StorageFailure {
                                    state: SharedContentMigrationState::DrawerIndexRebuilt,
                                    reason: format!("{e:?}"),
                                }
                            })?,
                            Arc::new(LocusDrawerContentSource::new(
                                self.estate_for(handle)
                                    .map_err(|e| SharedContentMigrationError::StorageFailure {
                                        state: SharedContentMigrationState::DrawerIndexRebuilt,
                                        reason: format!("{e:?}"),
                                    })?
                                    .clone(),
                            )),
                            // models_opt is consumed exactly once here; the
                            // outer function wrapped the Vec in Some() before
                            // entering the closure.
                            models_opt.take().expect("models consumed once by closure"),
                        )
                        .map_err(|e| {
                            SharedContentMigrationError::StorageFailure {
                                state: SharedContentMigrationState::DrawerIndexRebuilt,
                                reason: format!("{e:?}"),
                            }
                        })?,
                    ),
                };
                Some(built)
            } else {
                None
            };

        // 6. drawerIndexRebuilt — streamed in the intake's training order
        //    (`active_content_ids`), cursor-checkpointed; a resume continues
        //    after the cursor's position in that list (`rebuild_resume_index`),
        //    then reconciles the ids before that point, so the step never
        //    relies on the cursor alone for coverage.
        //    STRUCTURAL only: BM25 + checkpoints + stateless-slot vectors;
        //    trainable slots are deferred to basesTrained + providersCovered.
        if record.state < SharedContentMigrationState::DrawerIndexRebuilt {
            let engine = engine.as_ref().expect("engine exists below Verified");
            let all_ids = source.active_content_ids().map_err(|e| {
                SharedContentMigrationError::StorageFailure {
                    state: SharedContentMigrationState::DrawerIndexRebuilt,
                    reason: format!("{e:?}"),
                }
            })?;
            let cursor_position = rebuild_resume_index(&all_ids, record.rebuild_cursor.as_deref());
            let resume_from = cursor_position.unwrap_or(0);
            // Deferred-index window: the engine's vector write path rebuilds
            // the resident binary index from the full snapshot on every call,
            // which is O(n) per Drawer and quadratic over a large rebuild. The
            // window makes every write O(batch) and rebuilds the resident index
            // once at publish. Crash-safe: the vectors TABLE is the durable
            // source of truth. A crash inside the window loses only the resident
            // index, which the next open rebuilds from the table, and the
            // resumed run opens a fresh window.
            let deferred_vs = engine.shared_vector_store();
            deferred_vs.begin_deferred_index().map_err(|e| {
                SharedContentMigrationError::StorageFailure {
                    state: SharedContentMigrationState::DrawerIndexRebuilt,
                    reason: format!("begin_deferred_index: {e:?}"),
                }
            })?;
            let mut processed = record.rebuilt_content_count;
            if cursor_position.is_none() {
                // The cursor's Drawer left the list (retired or emptied)
                // between the interruption and this resume, so its position
                // is unknown. Walk the whole list: the engine skips every
                // Drawer whose index state is already current, so nothing is
                // indexed twice and nothing is skipped.
                eprintln!(
                    "shared-content migration: rebuild cursor not in the active list — rewalking from the start"
                );
                processed = 0;
            }
            for batch in all_ids[resume_from..].chunks(500) {
                // Pure tokenization/stateless embedding is bounded-parallel;
                // the engine reassembles input order and commits through one
                // serial writer. Publish the migration cursor only after the
                // entire durable batch succeeds.
                engine
                    .index_content_structural_batch(batch, now_millis)
                    .map_err(|e| SharedContentMigrationError::StorageFailure {
                        state: SharedContentMigrationState::DrawerIndexRebuilt,
                        reason: format!("{e:?}"),
                    })?;
                processed += batch.len();
                record.rebuild_cursor = batch.last().cloned();
                record.rebuilt_content_count = processed;
                store.save(&record, now_millis)?;
            }
            // Reconcile: a resumed run walks the ids before its resume point
            // through the same indexer. The engine skips every Drawer whose
            // index state is current (same revision, digest and index
            // version), so this is a no-op for ids the interrupted run
            // committed. It indexes any the cursor wrongly marked done: a
            // cursor written under a different list order (an earlier id order,
            // or a different tie order) can sit at a position whose prefix holds
            // ids that were never indexed. The cursor is not moved here; a crash
            // in this pass leaves it at or past this point, so the next resume
            // reconciles at least this prefix.
            for batch in all_ids[..resume_from].chunks(500) {
                engine
                    .index_content_structural_batch(batch, now_millis)
                    .map_err(|e| SharedContentMigrationError::StorageFailure {
                        state: SharedContentMigrationState::DrawerIndexRebuilt,
                        reason: format!("{e:?}"),
                    })?;
            }
            deferred_vs.publish_resident_index().map_err(|e| {
                SharedContentMigrationError::StorageFailure {
                    state: SharedContentMigrationState::DrawerIndexRebuilt,
                    reason: format!("publish_resident_index: {e:?}"),
                }
            })?;
            // Every listed id is covered once the reconcile pass ends, so the
            // final figure is the list's size, whatever the interrupted runs
            // counted.
            record.rebuild_cursor = all_ids.last().cloned();
            record.rebuilt_content_count = all_ids.len();
            record.state = SharedContentMigrationState::DrawerIndexRebuilt;
            store.save(&record, now_millis)?;
            check_shared_content_fault(self, record.state)?;
        }

        // 7. basesTrained — stream-train every trainable provider lacking a
        //    current basis (bounded pages; per-provider atomic basis+counts
        //    commit). Restart-idempotent per provider.
        if record.state < SharedContentMigrationState::BasesTrained {
            let engine = engine.as_ref().expect("engine exists below Verified");
            engine
                .train_trainable_slots(now_millis, false)
                .map_err(|e| SharedContentMigrationError::StorageFailure {
                    state: SharedContentMigrationState::BasesTrained,
                    reason: format!("{e:?}"),
                })?;
            record.provider_generations = Some(engine.provider_generations().into_iter().collect());
            record.state = SharedContentMigrationState::BasesTrained;
            store.save(&record, now_millis)?;
            check_shared_content_fault(self, record.state)?;
        }

        // 8. providersCovered — backfill ONLY the missing (Drawer, provider)
        //    representations under each provider's CURRENT basis generation.
        //    The durable coverage rows are the resume authority: progress
        //    figures may lag them, never lead.
        if record.state < SharedContentMigrationState::ProvidersCovered {
            let engine = engine.as_ref().expect("engine exists below Verified");
            // Engine generations are the durable truth (atomic commits);
            // reconcile the record's bookkeeping to them on resume.
            record.provider_generations = Some(engine.provider_generations().into_iter().collect());
            let deferred_vs = engine.shared_vector_store();
            deferred_vs.begin_deferred_index().map_err(|e| {
                SharedContentMigrationError::StorageFailure {
                    state: SharedContentMigrationState::ProvidersCovered,
                    reason: format!("begin_deferred_index: {e:?}"),
                }
            })?;
            engine
                .backfill_provider_coverage(now_millis, 500)
                .map_err(|e| SharedContentMigrationError::StorageFailure {
                    state: SharedContentMigrationState::ProvidersCovered,
                    reason: format!("{e:?}"),
                })?;
            deferred_vs.publish_resident_index().map_err(|e| {
                SharedContentMigrationError::StorageFailure {
                    state: SharedContentMigrationState::ProvidersCovered,
                    reason: format!("publish_resident_index: {e:?}"),
                }
            })?;
            record.state = SharedContentMigrationState::ProvidersCovered;
            store.save(&record, now_millis)?;
            check_shared_content_fault(self, record.state)?;
        }

        // 9. verified — structural checks PLUS per-provider coverage: every
        //    wired provider covers every active Drawer under its recorded
        //    basis generation.
        if record.state < SharedContentMigrationState::Verified {
            let engine_ref = engine.as_ref().expect("engine exists below Verified");
            verify(&record, &storage, &source, engine_ref)?;
            record.ensemble_fingerprint = Some(engine_ref.configuration_fingerprint());
            record.state = SharedContentMigrationState::Verified;
            store.save(&record, now_millis)?;
            check_shared_content_fault(self, record.state)?;
        }

        // 10. reclaimPending — capture the live reclaimable estimate through
        //    the storage maintenance surface (freelist pages × page size + WAL
        //    bytes; 0 on backends with nothing client-reclaimable).
        if record.state < SharedContentMigrationState::ReclaimPending {
            record.estimated_reclaimable_bytes =
                Some(storage.estimated_reclaimable_bytes().map_err(|error| {
                    SharedContentMigrationError::StorageFailure {
                        state: SharedContentMigrationState::Verified,
                        reason: format!("estimate reclaimable bytes: {error:?}"),
                    }
                })?);
            record.state = SharedContentMigrationState::ReclaimPending;
            store.save(&record, now_millis)?;
            check_shared_content_fault(self, record.state)?;
        }

        // `found_format` is the stamp read before any write in this run; the
        // follow-on ensemble upgrade also ends here, and it must not lower an
        // estate stamped past V1_1.
        stamp_hop_target_if_below(&storage, found_format, now_millis, record.state)?;

        Ok(report_for(&record))
        })();
        // On success, reset circuit-breaker failure history so a future
        // regression starts the failure count fresh.  On error, track the
        // failure and park the migration if the same error fires at the same
        // committed state CIRCUIT_BREAKER_THRESHOLD times consecutively.
        match result {
            Ok(report) => {
                if record.circuit_breaker.is_some() {
                    record.circuit_breaker = None;
                    // Best-effort; a save failure here must not mask success.
                    let _ = store.save(&record, now_millis);
                }
                Ok(report)
            }
            Err(error) => {
                // Same error description at the same committed state increments
                // the counter.  Any change in either resets it so transient
                // failures never park a healthy migration.
                let error_desc = error.brief_description();
                let failing_state = record.state;
                let mut cb = record.circuit_breaker.take().unwrap_or(CircuitBreakerState {
                    failure_count: 0,
                    last_failure_state: None,
                    last_failure_error: None,
                    parked_at: None,
                    parked_under_migration_version: None,
                });
                if cb.last_failure_state == Some(failing_state)
                    && cb.last_failure_error.as_deref() == Some(error_desc.as_str())
                {
                    cb.failure_count += 1;
                } else {
                    // Different error or different committed state: restart.
                    cb.failure_count = 1;
                    cb.last_failure_error = Some(error_desc.clone());
                    cb.last_failure_state = Some(failing_state);
                }
                if cb.failure_count >= CIRCUIT_BREAKER_THRESHOLD {
                    // chrono is not a direct dep of this crate; a unix-ms
                    // string is sufficient for the diagnostic display field.
                    cb.parked_at = Some(format!("unix-ms:{now_millis}"));
                    cb.parked_under_migration_version = Some(MIGRATION_VERSION.to_string());
                    eprintln!(
                        "shared-content migration parked after {} identical failures \
                         at {:?}: {}",
                        cb.failure_count, failing_state, error_desc
                    );
                }
                record.circuit_breaker = Some(cb);
                // Best-effort save; original error takes priority.
                let _ = store.save(&record, now_millis);
                Err(error)
            }
        }
    }

    fn clear_parked_shared_content_migration(
        &self,
        handle: &EstateHandle,
        now_millis: i64,
    ) -> Result<(), SharedContentMigrationError> {
        let Some(storage) = self.migration_storage(handle) else {
            return Ok(());
        };
        storage
            .migrate(&SharedContentMigrationStore::schema_declaration())
            .map_err(|e| SharedContentMigrationError::StorageFailure {
                state: SharedContentMigrationState::Discovered,
                reason: format!("{e:?}"),
            })?;
        let store = SharedContentMigrationStore::new(Arc::clone(&storage));
        let Some(mut record) = store.load()? else {
            return Ok(());
        };
        if record.circuit_breaker.as_ref().and_then(|cb| cb.parked_at.as_ref()).is_none() {
            return Ok(());
        }
        record.circuit_breaker = None;
        store.save(&record, now_millis)?;
        Ok(())
    }

    fn shared_content_migration_is_parked(&self, handle: &EstateHandle) -> bool {
        let Some(storage) = self.migration_storage(handle) else {
            return false;
        };
        let Ok(Some(record)) = SharedContentMigrationStore::new(Arc::clone(&storage)).load()
        else {
            return false;
        };
        let Some(cb) = &record.circuit_breaker else {
            return false;
        };
        cb.parked_at.is_some()
            && cb.parked_under_migration_version.as_deref() == Some(MIGRATION_VERSION)
    }
}
