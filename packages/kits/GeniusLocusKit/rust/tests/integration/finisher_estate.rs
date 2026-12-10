// Test support: the estate the `mootx01 drain` finisher tests run on, shared by
// the integration program (finisher_wal_bound_tests) and the validation program
// (finisher_wal_peak_tests, which includes this file by path).
//
// The estate is provisioned on SQLite the way the drain opens it: LocusKit, the
// Corpus and its VectorStore on `estate.sqlite`, the duty queue and the centroid
// rows on its queue sibling. `provision` files the drawers, settles their encode
// and span-encode debt, lowers the duty checkpoint bound and checkpoints every log
// with TRUNCATE, recording each file's busy value, so a log nothing pins is empty and
// every byte after it is the finisher's. `run_finisher` runs the finisher's
// heavy stages in its order.

use std::collections::BTreeMap;
use std::sync::Arc;

use corpus_kit::encoder::{EncoderError, EncoderModelSpec, Pooling, SpanEncoder};
use genius_locus_kit::brain::duty_queue::DutyKind;
use genius_locus_kit::coordinator::{EstateKind, EstateLifetime, EstateProvisionParams, SyncMode};
use genius_locus_kit::{EstateCoordinator, EstateHandle};
use locus_kit::drawer_operational::CaptureChannel;
use locus_kit::drawer_store::DrawerStore;
use locus_kit::drawer_store_inmemory::InMemoryDrawerStore;
use locus_kit::estate_types::{LatticeAnchor, OwnerCredentials};
use locus_kit::frames::CaptureFrame;
use persistence_kit::{BackendConfiguration, EstateConfiguration, Storage};
use uuid::Uuid;

use crate::scratch::ScratchDir;

const NOW: i64 = 1_800_000_000_000;

/// A sixteen-dimensional encoder whose vectors depend only on span length.
struct StubEncoder { spec: EncoderModelSpec }
impl SpanEncoder for StubEncoder {
    fn spec(&self) -> &EncoderModelSpec { &self.spec }
    fn encode_query(&self, _t: &str) -> Result<Vec<f32>, EncoderError> { let mut v = vec![0.0; 16]; v[0] = 1.0; Ok(v) }
    fn encode_spans(&self, spans: &[&str]) -> Result<Vec<Vec<f32>>, EncoderError> {
        Ok(spans.iter().map(|s| { let mut v = vec![0.0; 16]; v[s.len() % 16] = 1.0; v }).collect())
    }
}

/// A provisioned finisher estate in its own scratch directory.
pub struct FinisherEstate {
    coord: EstateCoordinator,
    handle: EstateHandle,
    /// Each estate `.sqlite` file with the busy value its TRUNCATE checkpoint returned before
    /// the finisher; the integration program asserts it, the validation program does not.
    #[allow(dead_code)]
    pub truncate_busy: Vec<(std::path::PathBuf, i64)>,
    /// The estate directory; the validation program samples its logs, the integration program
    /// only keeps it alive. Declared last so it is removed after the coordinator drops.
    #[allow(dead_code)]
    pub dir: ScratchDir,
}

impl FinisherEstate {
    /// Files `drawers` drawers into wing `bench`, drawer `i` in room `room-{i % rooms}`, and
    /// leaves the estate ready for the finisher with its duty checkpoint bound at
    /// `bound_pages`, after checkpointing every log with TRUNCATE and recording each busy
    /// value in `truncate_busy` (the integration program asserts they are 0).
    pub fn provision(drawers: usize, rooms: usize, bound_pages: i64) -> Self {
        let dir = ScratchDir::new("finisher-wal-bound");
        // The classifier's token is taken on the absent file, before any storage opens it.
        let new_database = genius_locus_kit::estate_database_classifier::sqlite_file(&dir.join("estate.sqlite"))
            .expect("classify the estate path")
            .expect("an absent estate file is new");
        let storage: Arc<dyn Storage> = Arc::new(persistence_kit::SqliteStorage::new(EstateConfiguration::new(Uuid::new_v4(),
            BackendConfiguration::Sqlite { path: dir.file("estate.sqlite"), busy_timeout_secs: 5.0 })).unwrap());
        let store: Arc<dyn DrawerStore> = Arc::new(InMemoryDrawerStore::with_dyn_storage(Arc::clone(&storage), NOW, None).unwrap());
        let mut coord = EstateCoordinator::new().with_identity_folder(dir.join("identity"));
        let handle = coord.provision(new_database, store, storage, None, OwnerCredentials::new("finisher-wal-bound"),
            EstateProvisionParams { estate_name: "Finisher WAL bound".into(), kind: EstateKind::Glk, zoom_window_low: 1,
                zoom_window_high: 10, framework_profile: "KnowledgeWork".into(), sync_mode: SyncMode::None,
                lifetime: EstateLifetime::Durable },
            vec![corpus_kit::EmbeddingModelConfig::Deterministic]).expect("provision");
        for start in (0..drawers).step_by(1_000) {
            let frames = (start..drawers.min(start + 1_000)).map(|i| {
                let mut frame = CaptureFrame::new(
                    &format!("finisher drawer {i} harbour ferry tide crossing lantern orchard {}", i % 37),
                    CaptureChannel::Typed, &format!("room-{}", i % rooms), LatticeAnchor::udc("000"), "finisher-wal", "deterministic");
                frame.wing = Some("bench".into());
                frame
            }).collect();
            coord.capture_batch(&handle, frames, NOW).unwrap();
        }
        coord.await_encode_drain(&handle).unwrap();
        coord.provision_embedding_provider(&handle, "encoder").unwrap();
        coord.register_span_encoder(&handle, Arc::new(StubEncoder { spec: EncoderModelSpec {
            model_id: "finisher-w16".into(), model_version: "1".into(), dim: 16, query_prefix: String::new(),
            doc_prefix: String::new(), pooling: Pooling::Mean, tokenizer_hash: "finisher".into(), window_words: 60,
            overlap_divisor: 2, max_spans: 8, max_sequence: 512 } }));
        loop {
            coord.enqueue_duty(&handle, DutyKind::SpanEncode, NOW).unwrap();
            let report = coord.drain_duty(&handle, DutyKind::SpanEncode, NOW).unwrap();
            if report.remaining_debt == 0 || report.units_paid == 0 { break; }
        }
        coord.set_duty_checkpoint_wal_pages(bound_pages);
        let truncate_busy = std::fs::read_dir(&dir).unwrap().filter_map(|e| e.ok().map(|e| e.path()))
            .filter(|p| p.extension().is_some_and(|x| x == "sqlite"))
            .map(|entry| {
                let outside = persistence_kit::encryption::sqlite_open_v2(&entry, rusqlite::OpenFlags::default())
                    .expect("SQLite initialisation refused")
                    .unwrap();
                let busy: i64 = outside.query_row("PRAGMA wal_checkpoint(TRUNCATE)", [], |r| r.get(0)).unwrap();
                (entry, busy)
            }).collect();
        FinisherEstate { coord, handle, truncate_busy, dir }
    }

    /// Runs the finisher's heavy stages in its order (a full container-centroid rebuild, the
    /// chest re-bin, the anomaly sweep, the basis retrain) and returns the units each duty paid.
    pub fn run_finisher(&mut self) -> BTreeMap<&'static str, usize> {
        let (coord, handle) = (&mut self.coord, &self.handle);
        coord.rebuild_all_container_centroid_lanes(handle, NOW, usize::MAX).expect("full centroid rebuild");
        let mut paid = BTreeMap::new();
        for kind in [DutyKind::ChestRebin, DutyKind::AnomalySweep] {
            loop {
                coord.enqueue_duty(handle, kind, NOW).unwrap();
                let report = coord.drain_duty(handle, kind, NOW).unwrap();
                *paid.entry(kind.wire_name()).or_insert(0) += report.units_paid;
                if report.remaining_debt == 0 || report.units_paid == 0 { break; }
            }
        }
        coord.enqueue_duty(handle, DutyKind::RetrainBasis, NOW).unwrap();
        paid.insert(DutyKind::RetrainBasis.wire_name(), coord.pay_duty_until_settled(handle, DutyKind::RetrainBasis, NOW).expect("retrain"));
        paid
    }
}
