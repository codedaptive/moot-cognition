// GROUP H (H-1 to H-6): each mode+scoring combo that falls back names its
// fallback as a degraded stage; the implemented combos record none.

use genius_locus_kit::recall::{
    GLKRecallMode, GLKRecallRequest, GLKRecallScoring, RecallFallbackPolicy, RecallOrigin,
};
use locus_kit::filter::{Filter, RecallFrame};

use super::open_wired_estate;
use super::support::{cap_frame, open_one, NOW};

// ---------------------------------------------------------------------------
// GROUP H — Scoring-fallback disposition parity (P1-2)
//
// Each exposed mode+scoring combo whose requested scoring is not a distinct
// implementation in that lane SURFACES the fallback as a named degraded stage,
// using the identical string vocabulary as the Swift port. The genuinely-
// implemented combos (UnionBest+MatrixAware; Hybrid/CorpusOnly+Rrf) record no
// fallback stage. Parity with Swift ScoringFallbackDispositionTests §13.
//
// H-1  LocusOnly + MatrixAware → "locusOnly.matrixAware"
// H-2  CorpusOnly + MatrixAware → "corpusOnly.matrixAware"
// H-3  Hybrid + MatrixAware → "hybrid.matrixAware"
// H-4  UnionBest + Rrf → "unionBest.rrf"
// H-5  SUBTLETY: UnionBest + MatrixAware → NO fallback (real weighted pipeline)
// H-6  SUBTLETY: Hybrid + Rrf → NO fallback (real RRF fusion)
// ---------------------------------------------------------------------------

#[test]
fn h1_locus_only_matrix_aware_surfaces_fallback() {
    let (mut coord, h) = open_one();
    coord.capture(&h, cap_frame("sedimentary basin formation", "geology"), NOW).expect("capture");
    let req = GLKRecallRequest::new(
        RecallFrame::new(vec![Filter::Unconfirmed]),
        GLKRecallMode::LocusOnly,
        GLKRecallScoring::MatrixAware,
        5,
        RecallFallbackPolicy::FailClosed,
        RecallOrigin::Internal,
    );
    let result = coord.recall_scored(&h, req, NOW + 1).expect("recall_scored");
    assert!(
        result.degraded_stages.iter().any(|s| s == "locusOnly.matrixAware"),
        "locusOnly+matrixAware must name the raw fallback; got: {:?}",
        result.degraded_stages
    );
}

#[test]
fn h2_corpus_only_matrix_aware_surfaces_fallback() {
    let (mut coord, h) = open_wired_estate();
    let req = GLKRecallRequest::new(
        RecallFrame::new(vec![Filter::Unconfirmed]),
        GLKRecallMode::CorpusOnly,
        GLKRecallScoring::MatrixAware,
        5,
        RecallFallbackPolicy::FailClosed,
        RecallOrigin::Internal,
    )
        .with_query_text("metamorphic rock formation");
    let result = coord.recall_scored(&h, req, NOW + 1).expect("recall_scored");
    assert!(
        result.degraded_stages.iter().any(|s| s == "corpusOnly.matrixAware"),
        "corpusOnly+matrixAware must name the rrf fallback; got: {:?}",
        result.degraded_stages
    );
}

#[test]
fn h3_hybrid_matrix_aware_surfaces_fallback() {
    let (mut coord, h) = open_wired_estate();
    let req = GLKRecallRequest::new(
        RecallFrame::new(vec![Filter::Unconfirmed]),
        GLKRecallMode::Hybrid,
        GLKRecallScoring::MatrixAware,
        5,
        RecallFallbackPolicy::FailClosed,
        RecallOrigin::Internal,
    )
        .with_query_text("metamorphic rock formation");
    let result = coord.recall_scored(&h, req, NOW + 1).expect("recall_scored");
    assert!(
        result.degraded_stages.iter().any(|s| s == "hybrid.matrixAware"),
        "hybrid+matrixAware must name the rrf fallback; got: {:?}",
        result.degraded_stages
    );
}

#[test]
fn h4_union_best_rrf_surfaces_fallback() {
    let (mut coord, h) = open_wired_estate();
    let req = GLKRecallRequest::new(
        RecallFrame::new(vec![Filter::Unconfirmed]),
        GLKRecallMode::UnionBest,
        GLKRecallScoring::Rrf,
        5,
        RecallFallbackPolicy::FailClosed,
        RecallOrigin::Internal,
    )
        .with_query_text("metamorphic rock formation");
    let result = coord.recall_scored(&h, req, NOW + 1).expect("recall_scored");
    assert!(
        result.degraded_stages.iter().any(|s| s == "unionBest.rrf"),
        "unionBest+rrf must name the raw fallback; got: {:?}",
        result.degraded_stages
    );
}

#[test]
fn h5_union_best_matrix_aware_records_no_fallback() {
    let (mut coord, h) = open_wired_estate();
    let req = GLKRecallRequest::new(
        RecallFrame::new(vec![Filter::Unconfirmed]),
        GLKRecallMode::UnionBest,
        GLKRecallScoring::MatrixAware,
        5,
        RecallFallbackPolicy::FailClosed,
        RecallOrigin::Internal,
    )
        .with_query_text("metamorphic rock formation");
    let result = coord.recall_scored(&h, req, NOW + 1).expect("recall_scored");
    assert!(
        !result.degraded_stages.iter().any(|s| s == "unionBest.rrf"
            || s == "unionBest.matrixAware"),
        "unionBest+matrixAware is the real weighted pipeline, not a fallback; got: {:?}",
        result.degraded_stages
    );
}

#[test]
fn h6_hybrid_rrf_records_no_fallback() {
    let (mut coord, h) = open_wired_estate();
    let req = GLKRecallRequest::new(
        RecallFrame::new(vec![Filter::Unconfirmed]),
        GLKRecallMode::Hybrid,
        GLKRecallScoring::Rrf,
        5,
        RecallFallbackPolicy::FailClosed,
        RecallOrigin::Internal,
    )
        .with_query_text("metamorphic rock formation");
    let result = coord.recall_scored(&h, req, NOW + 1).expect("recall_scored");
    assert!(
        !result.degraded_stages.iter().any(|s| s == "hybrid.matrixAware"),
        "hybrid+rrf is real RRF fusion, not a fallback; got: {:?}",
        result.degraded_stages
    );
}
