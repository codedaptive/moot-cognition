// Shared setup for the recall_scored_parity pieces: the estate opener, the
// capture frame, the request builder, the deterministic corpus and vector
// store, the seeded MatrixTier and the fully-wired estate.

use std::sync::Arc;

use corpus_kit::{CorpusContentEngine, EmbeddingModelConfig};
use genius_locus_kit::coordinator::EstateCoordinator;
use genius_locus_kit::handle::EstateHandle;
use genius_locus_kit::matrix::MatrixTier;
use genius_locus_kit::recall::{
    GLKRecallMode, GLKRecallRequest, GLKRecallScoring, RecallFallbackPolicy, RecallOrigin,
};
use locus_kit::drawer_operational::CaptureChannel;
use locus_kit::drawer_store_inmemory::InMemoryDrawerStore;
use locus_kit::estate_types::{LatticeAnchor, OwnerCredentials};
use locus_kit::filter::{Filter, RecallFrame};
use locus_kit::frames::CaptureFrame;
use persistence_kit::inmemory::InMemoryStorage;
use persistence_kit::{BackendConfiguration, EstateConfiguration, Storage};
use substrate_types::hlc::HLC;
use synapsekit::vector_store::VectorStore;

use crate::attached_corpus::{attached_corpus, register_attached};

pub(super) const NOW: i64 = 1_700_000_000;

// ---------------------------------------------------------------------------
// Shared test helpers
// ---------------------------------------------------------------------------

pub(super) fn open_one() -> (EstateCoordinator, genius_locus_kit::handle::EstateHandle) {
    let mut coord = EstateCoordinator::new();
    let store: Arc<dyn locus_kit::drawer_store::DrawerStore> =
        Arc::new(InMemoryDrawerStore::new(NOW, None).unwrap());
    let handle = coord
        .open(store, OwnerCredentials::new("owner"), 0, 100)
        .expect("open");
    (coord, handle)
}

pub(super) fn cap_frame(content: &str, room: &str) -> CaptureFrame {
    CaptureFrame::new(
        content,
        CaptureChannel::Typed,
        room,
        LatticeAnchor::udc("0"),
        "test-agent",
        "test-embed-v1",
    )
}

/// Test helper: build a GLKRecallRequest over the Unconfirmed filter with all
/// five control parameters required explicitly — no hidden defaults.
pub(super) fn unconfirmed_request(
    mode: GLKRecallMode,
    scoring: GLKRecallScoring,
    limit: usize,
) -> GLKRecallRequest {
    GLKRecallRequest::new(
        RecallFrame::new(vec![Filter::Unconfirmed]),
        mode,
        scoring,
        limit,
        RecallFallbackPolicy::FailClosed,
        RecallOrigin::Internal,
    )
}

/// The estate's attached corpus (deterministic embedding). It holds only the
/// drawers a test indexes.
pub(super) fn make_corpus_for_test(coord: &EstateCoordinator, h: &EstateHandle) -> Arc<CorpusContentEngine> {
    attached_corpus(coord, h, vec![EmbeddingModelConfig::Deterministic])
}

pub(super) fn make_vector_store_for_test() -> Arc<VectorStore> {
    let config = EstateConfiguration::new(uuid::Uuid::new_v4(), BackendConfiguration::InMemory);
    let storage: Arc<dyn Storage> = Arc::new(InMemoryStorage::new(config));
    Arc::new(
        VectorStore::open(storage)
            .expect("VectorStore::open"),
    )
}

fn hlc_for_test(ms: i64) -> HLC {
    HLC::new(ms, 0, 1)
}

/// Build a MatrixTier with two known rows so the co-occurrence matrix has
/// non-trivial entries. This gives the scorer a non-zero matrix signal to
/// differentiate from pure RRF.
pub(super) fn build_seeded_tier() -> MatrixTier {
    let mut tier = MatrixTier::new();
    // Row A: adjective_bitmap = 0b01 (bit 0 set), operational_bitmap = 0b10 (bit 1 set).
    tier.apply_capture(
        &[
            ("adjective".to_string(), 0b01_u64),
            ("operational".to_string(), 0b10_u64),
        ],
        &[],
        hlc_for_test(1000),
        1,
    );
    // Row B: same fields — builds up co-occurrence counts between the two bitmaps.
    tier.apply_capture(
        &[
            ("adjective".to_string(), 0b01_u64),
            ("operational".to_string(), 0b10_u64),
        ],
        &[],
        hlc_for_test(2000),
        1,
    );
    tier
}

/// Build a fully-wired estate (corpus + vector, one indexed drawer) so the
/// multi-lane path runs. Returns the coordinator and handle.
pub(crate) fn open_wired_estate() -> (EstateCoordinator, genius_locus_kit::handle::EstateHandle) {
    let (mut coord, h) = open_one();
    let drawer = coord
        .capture(&h, cap_frame("metamorphic rock formation pressure temperature", "geology"), NOW)
        .expect("capture");
    let corpus = make_corpus_for_test(&coord, &h);
    assert!(corpus.index_content(&drawer.id, NOW).expect("index"), "captured drawer must index");
    let vector_store = make_vector_store_for_test();
    let engram = corpus.embed(&drawer.content).expect("embed for index");
    vector_store
        .add_vector(&drawer.id, &engram, &corpus.model_id(), "1", NOW)
        .expect("add_vector");
    register_attached(&mut coord, &h, corpus);
    coord.register_vector_store(&h, vector_store);
    (coord, h)
}
