// An internal scored recall writes no recall traces in any mode; an external
// one writes them only through the central writer.

use std::sync::Arc;

use genius_locus_kit::coordinator::EstateCoordinator;
use genius_locus_kit::recall::{GLKRecallMode, GLKRecallScoring, RecallOrigin};
use locus_kit::drawer_store_inmemory::InMemoryDrawerStore;
use locus_kit::estate_types::OwnerCredentials;

use crate::attached_corpus::register_attached;

use super::support::{cap_frame, make_corpus_for_test, unconfirmed_request, NOW};

#[test]
fn internal_scored_recall_never_inherits_inner_trace_budget() {
    use locus_kit::drawer_store::DrawerStore;
    for mode in [GLKRecallMode::LocusOnly, GLKRecallMode::Hybrid,
                 GLKRecallMode::UnionBest, GLKRecallMode::CorpusOnly,
                 GLKRecallMode::NodeTreeNative] {
        let store = Arc::new(InMemoryDrawerStore::new(NOW, None).unwrap());
        let mut coord = EstateCoordinator::new();
        let handle = coord.open(store.clone(), OwnerCredentials::new("owner"), 0, 100).unwrap();
        let drawer = coord.capture(&handle, cap_frame("orchard radio calibration", "Lab"), NOW).unwrap();
        let corpus = make_corpus_for_test(&coord, &handle);
        assert!(corpus.index_content(&drawer.id, NOW).expect("index"), "captured drawer must index");
        register_attached(&mut coord, &handle, corpus);
        let mut request = unconfirmed_request(mode, GLKRecallScoring::MatrixAware, 10)
            .with_query_text("orchard radio calibration");
        request.frame.trace_limit = Some(10);
        request.trace_limit = Some(10);
        let result = coord.recall_scored(&handle, request.clone(), NOW + 1).unwrap();
        assert!(!result.hits.is_empty(), "{mode:?}");
        assert_eq!(store.count_recall_traces().unwrap(), 0, "internal {mode:?}");
        request.origin = RecallOrigin::External;
        let result = coord.recall_scored(&handle, request, NOW + 2).unwrap();
        assert_eq!(store.count_recall_traces().unwrap(), result.hits.len().min(10),
            "external traces come only from the central writer for {mode:?}");
    }
}
