//! Twins of Swift `LoadSpanEncoderTests`, through the recall-lane load of
//! `activate_span_encoder` and its test maker, and the span-encode cycle never
//! loading for a dead lane (GENIUSLOCUSKIT_SPEC § Span encoder activation,
//! "Dead lane"; the span-encode signal row). Also the registration of a
//! loaded encoder (Swift `ActivateSpanEncoderTests`): it is registered
//! watched, and the span rerank stage, with the manifest's `encoder_head` as
//! its head, only when a vector store is registered.

use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;

use corpus_kit::encoder::{EncoderError, EncoderModelSpec, SpanEncoder};
use genius_locus_kit::handle::EstateHandle;
use genius_locus_kit::{EncoderLane, EstateCoordinator};

use crate::span_encoder_lane_guard_support::{capture_drawers, span_debt, CountingModelResolver};
use crate::span_encoder_lane_support::{
    lane_detail, live_maker, open_estate_without_vector_store, EstateStores, ScriptedSpanEncoder, ENCODER_LANES, NOW,
};

/// An open estate whose model directory is found (counted in the returned
/// cell), so activation reaches its load.
fn open_estate_with_model_directory() -> (EstateCoordinator, EstateHandle, Arc<AtomicUsize>) {
    let mut coord = EstateCoordinator::new();
    let handle = EstateStores::new().open(&mut coord);
    let lookups = Arc::new(AtomicUsize::new(0));
    coord.set_model_directory_resolver(Box::new(CountingModelResolver(Arc::clone(&lookups))));
    (coord, handle, lookups)
}

#[test]
fn fatal_maker_turns_lane_off_and_returns_nil() {
    let (mut coord, handle, _) = open_estate_with_model_directory();
    coord.set_test_span_encoder_maker(Box::new(|_, _| Err(EncoderError::DeadlineExceeded("x".into()))));

    coord.activate_span_encoder(&handle, false);

    assert!(coord.span_encoder_for_lane(&handle, EncoderLane::Recall).is_none());
    assert_eq!(
        lane_detail(&coord, &handle, ENCODER_LANES[0]).as_deref(),
        Some("encoder off: load deadline exceeded (x)")
    );
}

#[test]
fn non_fatal_maker_leaves_lane_live_and_returns_nil() {
    let (mut coord, handle, _) = open_estate_with_model_directory();
    coord.set_test_span_encoder_maker(Box::new(|_, _| Err(EncoderError::LoadFailed("x".into()))));

    coord.activate_span_encoder(&handle, false);

    assert!(coord.registered_span_encoder(&handle).is_none());
    assert_eq!(lane_detail(&coord, &handle, ENCODER_LANES[0]).as_deref(), Some("encoder not loaded"));
}

/// A dead lane with no encoder registered: neither the span-encode cycle nor
/// the fact-vector pass asks the model resolver or the maker for a load.
#[test]
fn cycle_never_reactivates_a_dead_lane() {
    let (mut coord, handle, lookups) = open_estate_with_model_directory();
    let makes = Arc::new(AtomicUsize::new(0));
    let counted = Arc::clone(&makes);
    coord.set_test_span_encoder_maker(Box::new(move |_, _| {
        counted.fetch_add(1, Ordering::SeqCst);
        Ok(Arc::new(ScriptedSpanEncoder::live()) as Arc<dyn SpanEncoder>)
    }));
    capture_drawers(&coord, &handle, 1);
    let owed = span_debt(&coord, &handle);
    assert!(owed >= 1, "{owed}");
    coord.turn_span_encoder_lane_off_for_testing(&handle, &EncoderModelSpec::floor(), "dead");

    coord.run_span_encode_batch(&handle, NOW).expect("span-encode cycle");
    coord.prepare_fact_vector_pass(&handle).expect("fact pass prepare");

    assert_eq!((lookups.load(Ordering::SeqCst), makes.load(Ordering::SeqCst)), (0, 0));
    assert_eq!(span_debt(&coord, &handle), owed);
    assert_eq!(lane_detail(&coord, &handle, ENCODER_LANES[0]).as_deref(), Some("encoder off: dead"));
}

/// The loaded encoder is registered watched: its lane-fatal encode turns the lane off.
#[test]
fn live_activation_registers_watched_encoder() {
    let (mut coord, handle, _) = open_estate_with_model_directory();
    coord.set_test_span_encoder_maker(Box::new(|_, _| {
        Ok(Arc::new(ScriptedSpanEncoder::failing(EncoderError::ModelDead("test".into()))) as Arc<dyn SpanEncoder>)
    }));

    coord.activate_span_encoder(&handle, false);

    let encoder = coord.registered_span_encoder(&handle).expect("encoder registered");
    assert!(encoder.encode_query("q").is_err());
    assert_eq!(
        lane_detail(&coord, &handle, ENCODER_LANES[0]).as_deref(),
        Some("encoder off: encode model dead (test)")
    );
}

/// With a vector store registered, activation registers the span rerank
/// stage with the manifest's `encoder_head` as its head.
#[test]
fn live_activation_with_vector_store_registers_rerank() {
    let (mut coord, handle, _) = open_estate_with_model_directory();
    coord.provision_encoder_head(&handle, 7).expect("encoder_head");
    live_maker(&mut coord);

    coord.activate_span_encoder(&handle, false);

    assert!(coord.registered_span_encoder(&handle).is_some());
    assert!(coord.is_span_rerank_registered(&handle));
    assert_eq!(coord.span_rerank_head_for_testing(&handle), Some(7));
}

/// With no vector store, activation registers the encoder and no rerank stage.
#[test]
fn live_activation_without_vector_store_registers_no_rerank() {
    let (mut coord, handle) = open_estate_without_vector_store();
    live_maker(&mut coord);

    coord.activate_span_encoder(&handle, false);

    assert!(coord.registered_span_encoder(&handle).is_some());
    assert!(!coord.is_span_rerank_registered(&handle));
}
