// The outcome sequences and the paired tick controls are kept together so the
// census and generation contracts can be read alongside their setups.
use queuekit::QueueBackend;
use crate::theta_retrain_duty_claim_support::{Estate, KIND, NOW};

#[test]
fn theta_degraded_is_recorded() {
    let estate = Estate::new();
    estate.budget(true);
    let metrics = estate.tick_theta();
    assert!(metrics.iter().any(|m| m == "neuronkit.dream.theta_retrain_degraded"), "{metrics:?}");
    let coord = estate.coord.lock().unwrap();
    assert!(coord.basis_retrain_owed(&estate.handle).unwrap());
    coord.enqueue_owed_duties(&estate.handle, NOW).unwrap();
    assert_eq!(estate.queue().0.pending_count_for_stream(&KIND.stream_id()).unwrap(), 0);
}

#[test]
fn alpha_degraded_is_recorded() {
    let estate = Estate::with_drawers(60);
    let mut governor = estate.governor();
    let baseline = estate.tick(&mut governor, 1_700_000_000);
    assert!(baseline.iter().any(|m| m == "neuronkit.dream.theta_retrain"), "{baseline:?}");
    estate.grow_and_recall();
    estate.budget(true);
    let metrics = estate.tick(&mut governor, 1_700_000_060);
    assert!(metrics.iter().any(|m| m == "neuronkit.dream.auto_reindex_degraded"), "{metrics:?}");
    let coord = estate.coord.lock().unwrap();
    assert!(coord.basis_retrain_owed(&estate.handle).unwrap());
    coord.enqueue_owed_duties(&estate.handle, NOW).unwrap();
    assert_eq!(estate.queue().0.pending_count_for_stream(&KIND.stream_id()).unwrap(), 0);
}

#[test]
fn completed_theta_retrain_settles_retrain_census() {
    let estate = Estate::with_drawers(60);
    let mut governor = estate.governor();
    assert!(estate.coord.lock().unwrap().basis_retrain_owed(&estate.handle).unwrap());
    assert_eq!(estate.coord.lock().unwrap().duty_debt(&estate.handle, KIND).unwrap(), 1);
    estate.budget(true);
    let degraded = estate.tick(&mut governor, 1_700_000_000);
    assert!(degraded.iter().any(|m| m == "neuronkit.dream.theta_retrain_degraded"), "{degraded:?}");
    estate.budget(false);
    let completed = estate.tick(&mut governor, 1_700_086_400);
    assert!(completed.iter().any(|m| m == "neuronkit.dream.theta_retrain"), "{completed:?}");
    {
        let coord = estate.coord.lock().unwrap();
        assert!(!coord.basis_retrain_owed(&estate.handle).unwrap());
        assert_eq!(coord.duty_debt(&estate.handle, KIND).unwrap(), 0);
        coord.enqueue_owed_duties(&estate.handle, NOW).unwrap();
        assert_eq!(estate.queue().0.pending_count_for_stream(&KIND.stream_id()).unwrap(), 0);
    }
    estate.grow_and_recall();
    let coord = estate.coord.lock().unwrap();
    assert!(coord.basis_retrain_owed(&estate.handle).unwrap());
    // The fixed-time writes precede the census's wall-clock cursor; recount them.
    coord.duty_batch_ran(&estate.handle, KIND);
    coord.enqueue_owed_duties(&estate.handle, NOW + 86_400_000).unwrap();
    assert_eq!(estate.queue().0.pending_count_for_stream(&KIND.stream_id()).unwrap(), 1);
}

#[test]
fn completed_alpha_retrain_settles_retrain_census() {
    let estate = Estate::with_drawers(60);
    let mut governor = estate.governor();
    let baseline = estate.tick(&mut governor, 1_700_000_000);
    assert!(baseline.iter().any(|m| m == "neuronkit.dream.theta_retrain"), "{baseline:?}");
    assert!(!estate.coord.lock().unwrap().basis_retrain_owed(&estate.handle).unwrap());
    estate.grow_and_recall();
    assert_eq!(estate.coord.lock().unwrap().duty_debt(&estate.handle, KIND).unwrap(), 1);
    estate.budget(true);
    let degraded = estate.tick(&mut governor, 1_700_000_060);
    assert!(degraded.iter().any(|m| m == "neuronkit.dream.auto_reindex_degraded"), "{degraded:?}");
    estate.budget(false);
    estate.grow_and_recall();
    let completed = estate.tick(&mut governor, 1_700_000_120);
    assert!(completed.iter().any(|m| m == "neuronkit.dream.auto_reindex"), "{completed:?}");
    assert!(!completed.iter().any(|m| m == "neuronkit.dream.auto_reindex_degraded" || m == "neuronkit.dream.auto_reindex_error"), "{completed:?}");
    {
        let coord = estate.coord.lock().unwrap();
        assert!(!coord.basis_retrain_owed(&estate.handle).unwrap());
        assert_eq!(coord.duty_debt(&estate.handle, KIND).unwrap(), 0);
    }
    estate.grow_and_recall();
    let coord = estate.coord.lock().unwrap();
    assert!(coord.basis_retrain_owed(&estate.handle).unwrap());
    // The fixed-time writes precede the census's wall-clock cursor; recount them.
    coord.duty_batch_ran(&estate.handle, KIND);
    coord.enqueue_owed_duties(&estate.handle, NOW + 120_000).unwrap();
    assert_eq!(estate.queue().0.pending_count_for_stream(&KIND.stream_id()).unwrap(), 1);
}

// Compare identical ticks, with the control holding the claim lease. Both
// ticks include any other generation bumps; their difference isolates retrain.
fn generation_case(alpha: bool, limited: bool, deterministic: bool, expected: &str) {
    let measure = |held: bool| {
        let estate = if deterministic { Estate::deterministic(8) }
            else if alpha { Estate::with_drawers(60) } else { Estate::new() };
        let mut governor = estate.governor();
        if alpha {
            let baseline = estate.tick(&mut governor, 1_700_000_000);
            assert!(baseline.iter().any(|m| m == "neuronkit.dream.theta_retrain"), "{baseline:?}");
            estate.grow_and_recall();
        }
        estate.budget(limited);
        let lease = estate.claim_lease();
        let before = estate.generation();
        let seconds = if alpha { 1_700_000_060 } else { 1_700_000_000 };
        let metrics = if held { estate.tick_holding_claim(&mut governor, seconds, &lease) }
            else { estate.tick(&mut governor, seconds) };
        let delta = estate.generation() - before;
        if held { lease.release(); }
        (delta, metrics)
    };
    let (control, control_metrics) = measure(true);
    let (actual, metrics) = measure(false);
    assert!(control_metrics.iter().any(|m| m == if alpha { "neuronkit.dream.auto_reindex_degraded" } else { "neuronkit.dream.theta_retrain_degraded" }), "control: {control_metrics:?}");
    assert!(metrics.iter().any(|m| m == expected), "outcome: {metrics:?}");
    assert_eq!(actual as i64 - control as i64, 2, "control {control}, actual {actual}");
}

macro_rules! generation_cases {
    ($( $name:ident: $alpha:expr, $limited:expr, $deterministic:expr, $metric:expr; )*) => {
        $(#[test] fn $name() { generation_case($alpha, $limited, $deterministic, $metric); })*
    };
}

generation_cases! {
    theta_completed_generation: false, false, false, "neuronkit.dream.theta_retrain";
    theta_degraded_generation: false, true, false, "neuronkit.dream.theta_retrain_degraded";
    theta_error_generation: false, true, true, "neuronkit.dream.theta_retrain_error";
    alpha_completed_generation: true, false, false, "neuronkit.dream.auto_reindex";
    alpha_degraded_generation: true, true, false, "neuronkit.dream.auto_reindex_degraded";
}
