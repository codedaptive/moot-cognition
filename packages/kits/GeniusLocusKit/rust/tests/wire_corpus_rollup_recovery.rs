use std::sync::Arc;

use corpus_kit::corpus::EmbeddingModelConfig;
use genius_locus_kit::estate_format::{EstateFormatStore, EstateFormatVersion};
use genius_locus_kit::EstateCoordinator;
use locus_kit::drawer_operational::CaptureChannel;
use locus_kit::drawer_store::DrawerStore;
use locus_kit::drawer_store_inmemory::InMemoryDrawerStore;
use locus_kit::estate_types::{LatticeAnchor, OwnerCredentials};
use locus_kit::frames::CaptureFrame;
use persistence_kit::TypedValue;

#[test]
fn pending_rollup_recovery_stamps_the_callers_instant() {
    const T0: i64 = 1_600_000_000_000;
    const T: i64 = 1_700_000_000_000;

    let store: Arc<dyn DrawerStore> = Arc::new(InMemoryDrawerStore::new(T0, None).unwrap());
    let storage = store.storage().unwrap();
    let mut coord = EstateCoordinator::new();
    let handle = coord.open(store, OwnerCredentials::new("rollup-recovery"), 0, i64::MAX).unwrap();
    let estate = coord.estate_for(&handle).unwrap().clone();

    for (wing, room) in [("Science", "Lab"), ("Arts", "Studio")] {
        let mut frame = CaptureFrame::new(
            "seed drawer", CaptureChannel::Typed, room, LatticeAnchor::udc("001"),
            "rollup-recovery", "test-model",
        );
        frame.wing = Some(wing.to_owned());
        estate.capture(frame, T0).unwrap();
    }
    estate.set_meta("merkle_rollup_pending", "1").unwrap();
    EstateFormatStore::new(Arc::clone(&storage)).stamp(EstateFormatVersion::CURRENT, T0).unwrap();

    coord.wire_glk_substores(
        &handle, Arc::clone(&storage), vec![EmbeddingModelConfig::Deterministic], T,
    ).unwrap();

    assert_eq!(estate.meta("merkle_rollup_pending").unwrap().as_deref(), Some("0"));
    let nodes = storage.row_store().query("nodes", None, &[], None, None).unwrap();
    assert!(nodes.iter().any(|row| row.values.get("depth") == Some(&TypedValue::Int(0))));
    assert!(nodes.iter().any(|row| row.values.get("depth") == Some(&TypedValue::Int(1))));
    assert!(nodes.iter().any(|row| row.values.get("depth") == Some(&TypedValue::Int(2))));
    for node in nodes {
        assert_eq!(node.values.get("updated_at"), Some(&TypedValue::Timestamp(1_700_000_000_000)), "node: {:?}", node.values);
    }
}
