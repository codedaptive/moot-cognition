//! The capture, withdraw, expunge, reanchor and mutate verbs at the GLK boundary (CO-1 to CO-6).
use super::*;
use super::support::*;

fn unconfirmed() -> RecallFrame {
    // .full hydration so these tests can assert on content: a .structured
    // recall returns content == "" (spec § 7.3).
    let mut f = RecallFrame::new(vec![Filter::Unconfirmed]);
    f.hydration_level = HydrationLevel::Full;
    f.ordering = Ordering::ByEventTimeDesc;
    f
}

fn confirmed() -> RecallFrame {
    // Admit user-confirmed rows (the evaluator's default ceiling, here
    // explicit) so a confirmed row is returned by recall. .full hydration
    // so content assertions in the tests succeed (structured returns "").
    let mut f = RecallFrame::new(vec![Filter::UserConfirmed]);
    f.hydration_level = HydrationLevel::Full;
    f.ordering = Ordering::ByEventTimeDesc;
    f
}

// CO-1: capture then recall returns the captured drawer with matching
// content: the GLK boundary returns the estate's rows.
#[test]
// slow: the first coordinator capture writes SSC facts through enrichment_stage::facts and eidetic_lib::lookup and may wait for the once-per-process FDC load started in the background at estate open (first_capture_warmup.rs).
fn co1_capture_then_recall_returns_the_row() {
    let (coord, h) = open_one();
    let stored = coord.capture(&h, cap_frame("alpha"), NOW).expect("capture");
    assert_eq!(stored.content, "alpha");
    let rows = coord.recall(&h, unconfirmed(), NOW).expect("recall");
    assert_eq!(rows.len(), 1);
    assert_eq!(rows[0].id, stored.id);
    assert_eq!(rows[0].content, "alpha");
}

// CO-2: withdraw moves the row off the unconfirmed/active set — the verb
// reaches the real estate and mutates state.
#[test]
// slow: the first coordinator capture writes SSC facts through enrichment_stage::facts and eidetic_lib::lookup and may wait for the once-per-process FDC load started in the background at estate open (first_capture_warmup.rs).
fn co2_withdraw_transitions_state() {
    let (coord, h) = open_one();
    let stored = coord.capture(&h, cap_frame("beta"), NOW).expect("capture");
    coord
        .withdraw(&h, &stored.id, Some("obsolete"), NOW)
        .expect("withdraw");
    let rows = coord.recall(&h, unconfirmed(), NOW).expect("recall");
    assert!(
        rows.iter().all(|r| r.id != stored.id),
        "withdrawn row left the set"
    );
}

// CO-3: expunge without confirmation is refused at the boundary; the
// substrate is never reached.
#[test]
// slow: the first coordinator capture writes SSC facts through enrichment_stage::facts and eidetic_lib::lookup and may wait for the once-per-process FDC load started in the background at estate open (first_capture_warmup.rs).
fn co3_expunge_requires_confirmation() {
    let (coord, h) = open_one();
    let stored = coord.capture(&h, cap_frame("gamma"), NOW).expect("capture");
    let err = coord.expunge(&h, &stored.id, "cleanup", false, NOW,
        locus_kit::adjectives::AdjectiveSensitivity::Elevated, false).unwrap_err();
    assert_eq!(
        err,
        VerbDispatchError::Verb(VerbError::ExpungeNotConfirmed { row_id: stored.id })
    );
}

// LocusKit S-3 protects the row: the GLK expunge verb, which the
// ARIA erase and the consolidation defrag call, refuses a drawer that was
// accepted and then contested, superseded or withdrawn, as the typed
// `VerbError::EverAcceptedRefused` (the remap compares LocusKit's reason
// whole).
#[test]
// slow: the first coordinator capture writes SSC facts through enrichment_stage::facts and eidetic_lib::lookup and may wait for the once-per-process FDC load started in the background at estate open (first_capture_warmup.rs).
fn glk_expunge_refuses_a_drawer_that_was_ever_accepted() {
    use locus_kit::adjectives::Trust;
    use locus_kit::frames::MutationKind;
    for exit in ["contest", "supersede", "withdraw"] {
        let (coord, h) = open_one();
        let stored = coord.capture(&h, cap_frame(&format!("ever accepted {exit}")), NOW).expect("capture");
        coord.mutate(&h, &stored.id, MutationKind::CorrectTrust(Trust::Canonical), None).expect("trust");
        coord.mutate(&h, &stored.id, MutationKind::Accept, None).expect("accept");
        match exit {
            "contest" => coord.mutate(&h, &stored.id, MutationKind::Contest, None).expect("contest"),
            "supersede" => coord.mutate(&h, &stored.id, MutationKind::Supersede, None).expect("supersede"),
            _ => coord.withdraw(&h, &stored.id, Some("test"), NOW + 1).expect("withdraw"),
        }
        match coord.expunge(&h, &stored.id, "agent", true, NOW + 2,
            locus_kit::adjectives::AdjectiveSensitivity::Elevated, false).unwrap_err() {
            VerbDispatchError::Verb(VerbError::EverAcceptedRefused { verb }) => assert_eq!(verb, "expunge"),
            other => panic!("{exit}: expected the typed S-3 refusal, got {other:?}"),
        }
        let after = coord.estate_for(&h).expect("estate").drawer_by_id(&stored.id).expect("read").expect("row");
        assert!(after.tombstoned_at.is_none(), "{exit}: the drawer survives");
        assert_eq!(after.content, format!("ever accepted {exit}"));
    }
}

// CO-4: an empty reanchor (neither room nor lattice) is refused at the boundary.
#[test]
fn co4_empty_reanchor_is_refused() {
    let (coord, h) = open_one();
    let err = coord.reanchor(&h, "row-1", None, None, None).unwrap_err();
    assert_eq!(
        err,
        VerbDispatchError::Verb(VerbError::EmptyReanchor {
            row_id: "row-1".to_string()
        })
    );
}

// CO-5: mutate(Confirm) reaches the real estate and transitions the row's
// confirmation axis to UserConfirmed.
#[test]
// slow: the first coordinator capture writes SSC facts through enrichment_stage::facts and eidetic_lib::lookup and may wait for the once-per-process FDC load started in the background at estate open (first_capture_warmup.rs).
fn co5_mutate_confirm_transitions_confirmation() {
    use locus_kit::provenance::Confirmation;
    let (coord, h) = open_one();
    let stored = coord.capture(&h, cap_frame("delta"), NOW).expect("capture");
    coord
        .mutate(&h, &stored.id, MutationKind::Confirm, None)
        .expect("mutate confirm");
    // The row now satisfies the user-confirmed ceiling.
    let rows = coord.recall(&h, confirmed(), NOW).expect("recall");
    let row = rows
        .iter()
        .find(|r| r.id == stored.id)
        .expect("confirmed row present in recall");
    assert_eq!(row.confirmation(), Confirmation::UserConfirmed);
}

// CO-6: a verb on a closed handle surfaces EstateNotOpen from the estate lookup.
#[test]
fn co6_verb_on_closed_handle_is_estate_not_open() {
    let (mut coord, h) = open_one();
    coord.close(&h).expect("close");
    let err = coord.capture(&h, cap_frame("delta"), NOW).unwrap_err();
    assert_eq!(
        err,
        VerbDispatchError::EstateNotOpen {
            estate_uuid: h.estate_uuid
        }
    );
}
