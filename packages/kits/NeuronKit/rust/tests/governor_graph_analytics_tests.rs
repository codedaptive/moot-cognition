//! governor_graph_analytics_tests.rs — AutonomicGovernor graph-analytics duty (K-289).
//!
//! Contract vectors 1-4 of `governor-duty-parity`. The Swift reference is the
//! graph-analytics duty in `AutonomicGovernor.tick(now:)` and the
//! `AutonomicGovernor.GovernorReport.graphAnalyticsFired` field. Each test's doc comment
//! names its Swift twin in camelCase (R-14).
//!
//! Success criteria:
//!   1. Cadence 0 fires the duty on the first tick at epoch 4_000_000 s.
//!   2. With the default cadence (600 s), the first tick fires, a tick 1 s later does not,
//!      and a tick 600 s after the first fires again (the gate is `>=`, boundary inclusive).
//!   3. The host handler receives the tick's injected `now`, unchanged, on each fire.
//!   4. A handler that always fails is logged and never reaches the report; the cadence
//!      still advances, and the handler is called once per fire.
//!
//! Fixture: an InMemory estate, no SQLite I/O. Topology and pool reduce cadences are
//! `u64::MAX` at construction, and centrality, preference and GC are set to `u64::MAX`
//! through their setters. Each of those gates still opens on the first tick, because no
//! fire is recorded yet, and stays shut for the rest of the test. None of those duties
//! calls the graph-analytics handler. The graph-analytics cadence stays at its default
//! unless a test sets it.

use std::path::PathBuf;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use genius_locus_kit::coordinator::EstateCoordinator;
use genius_locus_kit::handle::EstateHandle;
use locus_kit::drawer_store::DrawerStore as LocusDrawerStore;
use locus_kit::drawer_store_inmemory::InMemoryDrawerStore;
use locus_kit::estate_types::OwnerCredentials;

use neuron_kit::autonomic_governor::{AutonomicGovernor, GraphAnalyticsHandler};

// ---------------------------------------------------------------------------
// Infrastructure
// ---------------------------------------------------------------------------

/// The instant every test starts from: epoch 5_000_000 s (contract t0).
const T0_SECS: u64 = 5_000_000;

/// The instant `secs` seconds after the Unix epoch.
fn epoch_at(secs: u64) -> SystemTime {
    UNIX_EPOCH + Duration::from_secs(secs)
}

fn make_coordinator_and_handle() -> (Arc<Mutex<EstateCoordinator>>, EstateHandle) {
    let store: Arc<dyn LocusDrawerStore> =
        Arc::new(InMemoryDrawerStore::new(0, None).expect("store"));
    let mut coord = EstateCoordinator::new();
    let handle = coord
        .open(store, OwnerCredentials::new("graph-analytics-test"), 0, 100)
        .expect("open");
    (Arc::new(Mutex::new(coord)), handle)
}

/// A governor with every other cadence-gated duty at `u64::MAX` (see the module doc). The
/// graph-analytics cadence is left at its default; each test that needs another cadence sets
/// it itself.
fn make_governor() -> AutonomicGovernor {
    let (coord, handle) = make_coordinator_and_handle();

    let mut gov = AutonomicGovernor::new_for_testing_with_pool(
        coord,
        handle,
        u64::MAX,         // topology cadence so large it never fires
        None,             // no topology sink
        u64::MAX,         // pool reduce cadence — never fires
        PathBuf::from("/dev/null"),
        PathBuf::from("/dev/null"),
    );
    gov.set_gc_sweep_cadence_ms(u64::MAX);
    gov.set_graph_centrality_cadence_ms(u64::MAX);
    gov.set_preference_cadence_ms(u64::MAX);
    gov
}

/// A handler that appends each `now` it receives to `sink` and returns `Ok`.
fn recording_handler(sink: Arc<Mutex<Vec<SystemTime>>>) -> GraphAnalyticsHandler {
    Box::new(
        move |_coord: &Arc<Mutex<EstateCoordinator>>,
              _handle: &EstateHandle,
              now: SystemTime|
              -> Result<(), String> {
            sink.lock().expect("recorder lock").push(now);
            Ok(())
        },
    )
}

/// A handler that increments `calls` on every invocation and always returns `Err`.
fn failing_handler(calls: Arc<AtomicUsize>) -> GraphAnalyticsHandler {
    Box::new(
        move |_coord: &Arc<Mutex<EstateCoordinator>>,
              _handle: &EstateHandle,
              _now: SystemTime|
              -> Result<(), String> {
            calls.fetch_add(1, Ordering::SeqCst);
            Err("graph analytics fixture failure".to_string())
        },
    )
}

// The five- and ten-minute cadences below let each test probe just before and at its boundary.
#[test]
fn topology_snapshot_fires_on_first_tick_and_holds_until_cadence() {
    let _guard = crate::serial::shared();
    let (coord, handle) = make_coordinator_and_handle();
    let mut gov = AutonomicGovernor::new_for_testing_with_pool(
        coord, handle, 300_000, None, u64::MAX,
        PathBuf::from("/dev/null"), PathBuf::from("/dev/null"),
    );
    gov.set_gc_sweep_cadence_ms(u64::MAX);
    gov.set_graph_centrality_cadence_ms(u64::MAX);
    gov.set_preference_cadence_ms(u64::MAX);
    let t0 = epoch_at(T0_SECS);

    assert!(gov.tick(t0).topology_snapshot_fired);
    assert!(!gov.tick(t0 + Duration::from_secs(299)).topology_snapshot_fired);
    assert!(gov.tick(t0 + Duration::from_secs(300)).topology_snapshot_fired);
}

#[test]
fn graph_centrality_fires_on_first_tick_and_holds_until_cadence() {
    let _guard = crate::serial::shared();
    let mut gov = make_governor();
    gov.set_graph_centrality_cadence_ms(600_000);
    let t0 = epoch_at(T0_SECS);

    assert!(gov.tick(t0).graph_centrality_fired);
    assert!(!gov.tick(t0 + Duration::from_secs(599)).graph_centrality_fired);
    assert!(gov.tick(t0 + Duration::from_secs(600)).graph_centrality_fired);
}

#[test]
fn preference_fires_on_first_tick_and_holds_until_cadence() {
    let _guard = crate::serial::shared();
    let mut gov = make_governor();
    gov.set_preference_cadence_ms(600_000);
    let t0 = epoch_at(T0_SECS);

    assert!(gov.tick(t0).preference_fired);
    assert!(!gov.tick(t0 + Duration::from_secs(599)).preference_fired);
    assert!(gov.tick(t0 + Duration::from_secs(600)).preference_fired);
}

// ---------------------------------------------------------------------------
// 1. Cadence 0 fires the duty on the first tick
// ---------------------------------------------------------------------------

/// With the graph-analytics cadence set to 0, the first tick at epoch 4_000_000 s reports
/// `graph_analytics_fired`.
/// Swift twin: `graphAnalyticsFiredOnFirstTick`.
#[test]
fn graph_analytics_fired_on_first_tick() {
    let _guard = crate::serial::shared();
    let mut gov = make_governor();
    gov.set_graph_analytics_cadence_ms(0);

    let report = gov.tick(epoch_at(4_000_000));

    assert!(
        report.graph_analytics_fired,
        "first tick with graph-analytics cadence 0 must report graph_analytics_fired"
    );
}

// ---------------------------------------------------------------------------
// 2. The default 600 s cadence gates the duty
// ---------------------------------------------------------------------------

/// With the default cadence (600 s, not overridden), the first tick at t0 fires, the tick at
/// t0 + 1 s does not, and the tick at t0 + 600 s fires again.
/// Swift twin: `graphAnalyticsRespectsInterval`.
#[test]
fn graph_analytics_respects_interval() {
    let _guard = crate::serial::shared();
    let mut gov = make_governor();
    let t0 = epoch_at(T0_SECS);

    let first = gov.tick(t0);
    let inside = gov.tick(t0 + Duration::from_secs(1));
    let boundary = gov.tick(t0 + Duration::from_secs(600));

    assert!(first.graph_analytics_fired, "first tick at t0 must fire");
    assert!(
        !inside.graph_analytics_fired,
        "tick at t0 + 1 s must not fire inside the 600 s default cadence"
    );
    assert!(
        boundary.graph_analytics_fired,
        "tick at t0 + 600 s must fire once the 600 s default cadence has elapsed"
    );
}

// ---------------------------------------------------------------------------
// 3. The handler receives the injected `now`
// ---------------------------------------------------------------------------

/// The handler runs on each tick the duty fires, and it receives that tick's injected `now`
/// unchanged. The tick at t0 + 1 s does not fire, so the handler records exactly t0 and
/// t0 + 600 s.
/// Swift twin: `graphAnalyticsHandlerReceivesInjectedNow`.
#[test]
fn graph_analytics_handler_receives_injected_now() {
    let _guard = crate::serial::shared();
    let mut gov = make_governor();
    let recorded: Arc<Mutex<Vec<SystemTime>>> = Arc::new(Mutex::new(Vec::new()));
    gov.set_graph_analytics_handler(recording_handler(Arc::clone(&recorded)));

    let t0 = epoch_at(T0_SECS);
    let t_boundary = t0 + Duration::from_secs(600);
    let _ = gov.tick(t0);
    let _ = gov.tick(t0 + Duration::from_secs(1));
    let _ = gov.tick(t_boundary);

    let seen = recorded.lock().expect("recorder lock").clone();
    assert_eq!(
        seen,
        vec![t0, t_boundary],
        "handler must receive exactly the injected now of each fired tick"
    );
}

// ---------------------------------------------------------------------------
// 4. A failing handler keeps the cadence
// ---------------------------------------------------------------------------

/// A handler that always returns `Err` does not change the duty's cadence. It fires at t0
/// (handler called once), does not fire at t0 + 1 s (no call), and fires at t0 + 600 s
/// (handler called twice in total). The error never reaches the report.
/// Swift twin: `graphAnalyticsHandlerErrorKeepsCadence`.
#[test]
fn graph_analytics_handler_error_keeps_cadence() {
    let _guard = crate::serial::shared();
    let mut gov = make_governor();
    let calls = Arc::new(AtomicUsize::new(0));
    gov.set_graph_analytics_handler(failing_handler(Arc::clone(&calls)));

    let t0 = epoch_at(T0_SECS);

    let first = gov.tick(t0);
    assert!(first.graph_analytics_fired, "first tick must fire even though the handler fails");
    assert_eq!(calls.load(Ordering::SeqCst), 1, "handler must be called once on the first fire");

    let inside = gov.tick(t0 + Duration::from_secs(1));
    assert!(
        !inside.graph_analytics_fired,
        "tick at t0 + 1 s must not fire: a handler error must not reset the cadence"
    );
    assert_eq!(
        calls.load(Ordering::SeqCst),
        1,
        "handler must not be called on a tick the cadence did not fire"
    );

    let boundary = gov.tick(t0 + Duration::from_secs(600));
    assert!(
        boundary.graph_analytics_fired,
        "tick at t0 + 600 s must fire again after a failed first fire"
    );
    assert_eq!(calls.load(Ordering::SeqCst), 2, "handler must be called twice across both fires");
}
