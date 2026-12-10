use std::{collections::BTreeMap, sync::Arc};
use genius_locus_kit::{brain::duty_queue::DutyKind, estate_preference::{EstatePreferenceKey, EstatePreferenceValue},
    lattice_scoring::LatticeScorerActivation, lattice_suggestion_adapter::LatticeScorePolicy};
use lattice_lib::lattice_scoring::{LatticeLabel, LatticeLabelCatalog};
use super::fact_extraction_off_support::{assert_extraction_off, capture, estate, NOW};
use super::lattice_off_fixture::Scorer;

macro_rules! estate_case {
    ($name:ident, $on:expr) => {
        #[test]
        fn $name() {
            let (mut kit, handle, store) = estate();
            if $on {
                kit.provision_preference(&handle, EstatePreferenceKey::FactExtraction, EstatePreferenceValue::On, NOW).unwrap();
                kit.set_worker_preference_json(&handle, "feature_preference.fact-extraction",
                    r#"{"taskId":"fact-extraction","enabled":true}"#, NOW).unwrap();
            }
            assert_extraction_off(&mut kit, &handle, store.as_ref());
        }
    };
}
estate_case!(fact_extraction_off_fresh, false);
estate_case!(fact_extraction_off_stored_on, true);

fn lattice_scores_with_fact_extraction_off(stored_off: bool) {
        let (mut kit, handle, _) = estate();
        if stored_off {
            kit.provision_preference(&handle, EstatePreferenceKey::FactExtraction, EstatePreferenceValue::Off, NOW).unwrap();
        }
        let source = capture(&mut kit, &handle);
        let catalog = LatticeLabelCatalog::new("fact-off-catalog", &"a".repeat(64), "en", 1,
            vec![LatticeLabel::new("600", "fdc:600", "Technology", vec!["000".into(), "600".into()])]);
        let policy = LatticeScorePolicy { catalog_id: catalog.catalog_id.clone(), policy_revision: "v1".into(),
            quality_ranks: BTreeMap::from([("test".into(), 1)]), minimum_score_by_profile: BTreeMap::from([("test".into(), 0.85)]) };
        kit.activate_lattice_scorer(&handle, LatticeScorerActivation { scorer: Arc::new(Scorer), catalog, policy }).unwrap();
        assert!(kit.enqueue_duty(&handle, DutyKind::LatticeScore, NOW).unwrap(), "stored_off={stored_off}");
        assert_eq!(kit.drain_duty(&handle, DutyKind::LatticeScore, NOW).unwrap().units_paid, 1, "stored_off={stored_off}");
        let scores = kit.review_active_lattice_scores(&handle, &[source]).unwrap();
        assert_eq!(scores.iter().map(|score| score.suggested_code.as_str()).collect::<Vec<_>>(), vec!["600"], "stored_off={stored_off}");
}

macro_rules! lattice_case {
    ($name:ident, $stored_off:expr) => {
        #[test]
        fn $name() { lattice_scores_with_fact_extraction_off($stored_off); }
    };
}
lattice_case!(lattice_scores_with_fact_extraction_off_fresh, false);
lattice_case!(lattice_scores_with_fact_extraction_off_stored, true);
