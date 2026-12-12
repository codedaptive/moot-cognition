use std::sync::Arc;

use genius_locus_kit::brain::duty_queue::DutyKind;
use genius_locus_kit::{EstateCoordinator, EstateHandle};
use locus_kit::drawer_operational::CaptureChannel;
use locus_kit::drawer_store::DrawerStore;
use locus_kit::drawer_store_sqlite::SqliteDrawerStore;
use locus_kit::estate_types::{LatticeAnchor, OwnerCredentials};
use locus_kit::frames::CaptureFrame;
use persistence_kit::{BackendConfiguration, SqliteStorage, Storage};
use queuekit::{PersistenceKitBackend, QueueBackend};

pub const NOW: i64 = 1_790_000_100_000;
pub const KIND: DutyKind = DutyKind::RetrainBasis;

pub fn open(path: &str) -> (EstateCoordinator, EstateHandle, Arc<dyn Storage>) {
    let store = SqliteDrawerStore::from_path(path, NOW / 1000, None, 5.0).unwrap();
    let storage = store.storage().unwrap();
    let mut coord = EstateCoordinator::new();
    let handle = coord.open(Arc::new(store), OwnerCredentials::new("duty-reclaim"), 0, 100).unwrap();
    (coord, handle, storage)
}

pub fn queue(storage: &dyn Storage) -> (PersistenceKitBackend, std::path::PathBuf) {
    let cfg = storage.configuration().queue_sibling("queue.sqlite").unwrap();
    let path = match &cfg.backend {
        BackendConfiguration::Sqlite { path, .. } => std::path::PathBuf::from(path),
        _ => panic!("SQLite queue sibling expected"),
    };
    let backing: Arc<dyn Storage> = Arc::new(SqliteStorage::new(cfg).unwrap());
    (PersistenceKitBackend::new(backing), path)
}

pub fn claimed(path: &str) -> std::path::PathBuf {
    let (coord, handle, storage) = open(path);
    assert!(coord.enqueue_duty(&handle, KIND, NOW).unwrap());
    assert_eq!(coord.claim_duty_jobs(&handle, KIND, NOW).unwrap().len(), 1);
    let (q, sibling) = queue(storage.as_ref());
    assert_eq!(q.in_flight_count_for_stream(&KIND.stream_id()).unwrap(), 1);
    drop(q);
    drop(storage);
    drop(coord);
    sibling
}

fn index_documents(coord: &EstateCoordinator, handle: &EstateHandle, corpus: &corpus_kit::CorpusContentEngine, documents: usize, now: i64) {
    let frames = (0..documents).map(|i| CaptureFrame::new(
        format!("harbour crossing ferry timetable document {now}-{i}"), CaptureChannel::Typed,
        "retrain", LatticeAnchor::udc("100"), "duty-reclaim", "test",
    )).collect();
    let drawers = coord.estate_for(handle).unwrap().capture_batch(frames, now).unwrap();
    for drawer in drawers { assert!(corpus.index_content_structural(&drawer.id, now).unwrap()); }
}

pub fn corpus(coord: &mut EstateCoordinator, handle: &EstateHandle, documents: usize) {
    let corpus = crate::attached_corpus::attached_corpus(coord, handle, corpus_kit_providers::default_ensemble());
    index_documents(coord, handle, &corpus, documents, NOW);
    crate::attached_corpus::register_attached(coord, handle, corpus);
}

/// The wall clock in epoch milliseconds, narrowed from seconds by the
/// census's rounding rule. These tests' census readings follow it, so a write
/// stamped after it is folded by the next reading.
pub fn wall_now_ms() -> i64 {
    substrate_types::epoch_millis::epoch_millis_from_secs(queuekit::wall_now_secs())
}

pub fn grow_corpus(coord: &EstateCoordinator, handle: &EstateHandle, documents: usize) {
    let now = wall_now_ms().max(NOW) + 1_000;
    index_documents(coord, handle, coord.corpus_for(handle).unwrap().as_ref(), documents, now);
}
