//! `EstateCoordinator::wire_substores_mode`.
//! Over 150 lines: one method; splitting it would be a logic edit, outside this mechanical conversion.

use super::*;

impl EstateCoordinator {
    pub(super) fn wire_substores_mode(
        &mut self,
        handle: &EstateHandle,
        kind: EstateKind,
        backing_storage: Arc<dyn Storage>,
        embedding_models: Vec<EmbeddingModelConfig>,
        now_millis: i64,
        allow_startup_persistence: bool,
    ) -> Result<(), GeniusLocusKitError> {
        if kind == EstateKind::LocusOnly {
            // LocusKit only — no sub-store wiring needed.
            return Ok(());
        }
        // Runtime admission checks the format before opening or reconciling any
        // sub-store; only explicit creation or upgrade may stamp the format.
        crate::estate_format::EstateFormatStore::new(Arc::clone(&backing_storage))
            .require_current()
            .map_err(|error| GeniusLocusKitError::UnderlyingEstateFailure {
                reason: format!("{error:?}"),
            })?;
        if kind == EstateKind::Glk && !allow_startup_persistence {
            // Frozen read-only open: never create or migrate. The composite for
            // the stored ledger version is registered with `open_existing` (no
            // DDL, no write) before the engine opens, as Swift `wireSubstores`
            // registers it, so the engine's reads of the attached profile and
            // the vectors are declared on this instance. `open_existing`
            // refuses a ledger other than that declaration's version and a
            // missing table or column. Format 1.14 (LocusKit v21, before the
            // ADR-037 template mask) and format 1.15 (GeniusLocusKitDerivations
            // v1, before the quality rank) each have their own declaration; the
            // selection is Swift's, step for step.
            let current = crate::hydration::composite_schema();
            let stored = backing_storage.current_schema_version_for(&current.kit_id).map_err(|e| {
                GeniusLocusKitError::UnderlyingEstateFailure {
                    reason: format!("GLK composite schema read failed: {e:?}"),
                }
            })?;
            let pre_template_mask = crate::hydration::pre_template_mask_composite_schema();
            let pre_quality_rank = crate::hydration::pre_quality_rank_composite_schema();
            let schema = if stored < crate::hydration::pre_p06_composite_schema().version {
                crate::hydration::pre_p03_composite_schema()
            } else if stored < pre_template_mask.version {
                crate::hydration::pre_p06_composite_schema()
            } else if stored < pre_quality_rank.version {
                pre_template_mask
            } else if stored < current.version {
                pre_quality_rank
            } else {
                current
            };
            backing_storage.open_existing(&schema).map_err(|e| {
                GeniusLocusKitError::UnderlyingEstateFailure {
                    reason: format!("frozen GLK composite open failed: {e:?}"),
                }
            })?;
        }
        // EVERY GLK Corpus is constructed attached + WholeContent over the
        // LocusKit-backed adapter (shared-content 1.1 decision lock);
        // `register_corpus` refuses any other engine.
        let estate = self
            .estate_for(handle)
            .map_err(|e| GeniusLocusKitError::UnderlyingEstateFailure {
                reason: format!("estate lookup for engine wiring failed: {:?}", e),
            })?
            .clone();
        let config = CorpusContentConfiguration::new(
            CorpusOperatingMode::Attached,
            CorpusIndexUnitPolicy::WholeContent,
        )
        .map_err(|e| GeniusLocusKitError::UnderlyingEstateFailure {
            reason: format!("engine configuration: {:?}", e),
        })?;
        let content_source = Arc::new(LocusDrawerContentSource::new(estate));
        let corpus = if allow_startup_persistence {
            CorpusContentEngine::open(Arc::clone(&backing_storage), config, content_source, embedding_models)
        } else {
            CorpusContentEngine::open_readonly(Arc::clone(&backing_storage), config, content_source, embedding_models)
        }
        .map_err(|e| GeniusLocusKitError::UnderlyingEstateFailure {
            reason: format!("engine open failed for {:?} estate: {:?}", kind, e),
        })?;
        if allow_startup_persistence {
            corpus.reconcile_configured_providers(now_millis).map_err(|e| GeniusLocusKitError::UnderlyingEstateFailure {
                reason: format!("provider reconciliation failed: {e:?}"),
            })?;
        }
        let corpus = Arc::new(corpus);
        self.register_corpus(handle, Arc::clone(&corpus))?;
        self.register_corpus_index_state(
            handle,
            Arc::new(corpus_kit::CorpusIndexStateStore::new(Arc::clone(&backing_storage))),
        );
        if kind == EstateKind::Glk {
            // BORROW the engine's single dense VectorStore for GLK's
            // scored-recall lane — one store, one resident array, one sidecar.
            self.register_vector_store(handle, corpus.shared_vector_store());
            // Apply the composite GLK schema so all component kit tables
            // (LocusKit, SynapseKit, CorpusKit) are registered under the
            // "GeniusLocusKit" composite kit ID, so the version gate in the
            // replication primitive sees the correct composite version for
            // this estate. Idempotent (CREATE TABLE IF NOT EXISTS).
            // A frozen open registered the composite before the engine opened.
            if allow_startup_persistence {
                backing_storage
                    .open(&crate::hydration::composite_schema())
                    .map_err(|e| GeniusLocusKitError::UnderlyingEstateFailure {
                        reason: format!("GLK composite schema open failed: {e:?}"),
                    })?;
            }
        }
        // CorpusKit owns the encode pipeline: install the on_encoded encode
        // rider (rollup + structural fingerprint lane entry + marker),
        // then mount the Corpus's own ingest queue + drain worker pool. Rider
        // BEFORE mount: the mount opens the persisted queue and starts the
        // drain worker at once, so a backlog resumed at serve open must find
        // the rider already installed or it encodes without the rider's
        // work. A provisioned estate mounts an empty queue, so the ordering
        // is equally correct there.
        // GLK only coordinates the two kits — it never performs the encode.
        if allow_startup_persistence {
            if let Err(error) = self.note_container_centroids_born_empty(handle, now_millis) {
                eprintln!("[glk] born-empty centroid token not written: {error:?}");
            }
            self.wire_corpus_on_encoded(handle, now_millis);
        }
        // Act on the estate's `embedding_provider` manifest key here, inside
        // the wire step, so every path that wires a Corpus (provision, the
        // db-composition rebuild, a host open) sees the same activation —
        // (`apply_provisioned_embedding_provider`). "encoder" registers the span
        // encoder; the Corpus ensemble is never modified by this call. A
        // writable open seeds the encoder_models row when it has no active
        // row; a read-preserving open never
        // seeds.
        if allow_startup_persistence {
            self.apply_provisioned_embedding_provider(handle);
        } else {
            self.apply_existing_provisioned_embedding_provider(handle);
        }
        if allow_startup_persistence {
            corpus.mount_ingest_queue().map_err(|e| GeniusLocusKitError::UnderlyingEstateFailure {
                reason: format!("Corpus::mount_ingest_queue failed: {e:?}"),
            })?;
        }
        Ok(())
    }
}
