//! The typed write boundary: capture, settle, the fixed FDC key and handle refusals.
use super::*;
use super::support::*;

#[test]
fn typed_write_boundary_captures_settles_and_stamps_fixed_fdc_key() {
    use locus_kit::dataset_handle::DatasetColumnSummary;
    use locus_kit::tunnel_review_ledger::TunnelReviewLedger;
    use locus_kit::tunnel_operational::{TunnelKind, TunnelLifecycle, TunnelOriginClass};

    let (coord, handle) = open_one();
    let mut accept_frame = tunnel_frame("source", "target", "accept");
    accept_frame.kind = TunnelKind::Contradicts;
    accept_frame.origin_class = TunnelOriginClass::Derived;
    accept_frame.lifecycle = TunnelLifecycle::Proposed;
    let accepted = coord
        .capture_tunnel(&handle, accept_frame, NOW)
        .expect("typed capture accept");

    let mut reject_frame = tunnel_frame("source", "target", "reject");
    reject_frame.kind = TunnelKind::Contradicts;
    reject_frame.origin_class = TunnelOriginClass::Derived;
    reject_frame.lifecycle = TunnelLifecycle::Proposed;
    let rejected = coord
        .capture_tunnel(&handle, reject_frame, NOW)
        .expect("typed capture reject");

    coord
        .settle_tunnel(&handle, &accepted.id, true, "accept-reviewer", Some("approved"), NOW + 1)
        .expect("typed accept");
    coord
        .settle_tunnel(&handle, &rejected.id, false, "reject-reviewer", Some("declined"), NOW + 1)
        .expect("typed reject");
    let estate = coord.estate_for(&handle).expect("estate");
    let accepted_after = estate.get_tunnel(&accepted.id).unwrap().unwrap();
    let rejected_after = estate.get_tunnel(&rejected.id).unwrap().unwrap();
    assert_eq!(accepted_after.lifecycle(), TunnelLifecycle::Active);
    assert_eq!(rejected_after.lifecycle(), TunnelLifecycle::Withdrawn);
    // Tunnels have no row-audit event. reviewed_by is the canonical
    // ledger record of the lifecycle reviewer, atomically written with
    // the lifecycle bitmap by the established substrate verb.
    assert_eq!(accepted_after.ext.as_deref(), Some("{\"reviewedBy\":\"accept-reviewer\"}"));
    assert_eq!(rejected_after.ext.as_deref(), Some("{\"reviewedBy\":\"reject-reviewer\"}"));
    assert_eq!(
        TunnelReviewLedger::parse(accepted_after.ext.as_deref()).unwrap().reviewed_by.as_deref(),
        Some("accept-reviewer")
    );
    assert_eq!(
        TunnelReviewLedger::parse(rejected_after.ext.as_deref()).unwrap().reviewed_by.as_deref(),
        Some("reject-reviewer")
    );

    let dataset = coord
        .capture_dataset_handle(
            &handle,
            Uuid::new_v4(),
            vec![DatasetColumnSummary { name: "name".to_string(), data_type: "TEXT".to_string() }],
            0,
            "typed boundary test",
            None,
            "datasets",
            "agent",
            0,
            "004",
            NOW,
        )
        .expect("typed dataset capture");
    assert_eq!(dataset.content_kind(), ContentKind::Dataset);
    assert_eq!(dataset.udc_code, "004");
    assert!(dataset.udc_facets.is_none());
    assert!(dataset.wikidata_qid.is_none());
    assert!(dataset.wikidata_qids_secondary.is_none(),
        "the typed dataset seam is UDC-only until LocusKit gains typed dataset facet/QID slots");

    coord
        .stamp_fdc_recalculation_floor(&handle, "fdc-v4-test")
        .expect("fixed-key floor stamp");
    assert_eq!(estate.meta("aria.fdc.recalced_data_version").unwrap().as_deref(), Some("fdc-v4-test"));

    coord
        .reanchor_anchor(
            &handle,
            &dataset.id,
            LatticeAnchor {
                udc_code: "005".to_string(),
                udc_facets: Some("005,005.1".to_string()),
                wikidata_qid: Some("Q4".to_string()),
                wikidata_qids_secondary: Some("Q5,Q6".to_string()),
            },
            "anchor-reviewer",
            "typed anchor correction",
        )
        .expect("typed reanchor");
    let reanchored = estate.get_drawer(&dataset.id).unwrap().unwrap();
    assert_eq!(reanchored.udc_code, "005");
    assert_eq!(reanchored.udc_facets.as_deref(), Some("005,005.1"));
    assert_eq!(reanchored.wikidata_qid.as_deref(), Some("Q4"));
    assert_eq!(reanchored.wikidata_qids_secondary.as_deref(), Some("Q5,Q6"));
    let reanchor_event = estate.audit_trail(&dataset.id).unwrap().pop().unwrap();
    assert_eq!(reanchor_event.actor, "anchor-reviewer");
    assert_eq!(reanchor_event.reason.as_deref(), Some("typed anchor correction"));
    // The reanchor API generates its timestamp internally;
    // it must still append a post-capture HLC event.
    assert!(reanchor_event.hlc.physical_time > NOW * 1_000);
}

#[test]
fn typed_write_boundary_rejects_quiesced_and_stale_handles() {
    let (mut coord, handle) = open_one();
    coord.quiesce(&handle).expect("quiesce");
    let err = coord
        .capture_tunnel(&handle, tunnel_frame("source", "target", "blocked"), NOW)
        .expect_err("quiesced capture must fail");
    assert!(matches!(err, VerbDispatchError::EstateQuiesced { .. }));

    let (mut coord, handle) = open_one();
    coord.close(&handle).expect("close");
    let err = coord
        .stamp_fdc_recalculation_floor(&handle, "stale")
        .expect_err("stale stamp must fail");
    assert!(matches!(err, VerbDispatchError::EstateNotOpen { .. }));
}
