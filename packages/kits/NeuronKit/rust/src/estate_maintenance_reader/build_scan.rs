// estate_maintenance_reader/build_scan.rs
//
// The `build_scan` function.
// Over 150 lines: one function.

use genius_locus_kit::{DrawerState, EstateCoordinator, EstateHandle, VerbDispatchError};
use locus_kit::drawer::Drawer;
use crate::maintenance_cycle::MaintenanceScan;
use crate::maintenance_decision::{AgedRow, DriftRow};

use super::audit_verdict_from_report::audit_verdict_from_report;
use super::age_seconds_since::age_seconds_since;
use super::drift_fraction_for_severity::drift_fraction_for_severity;
use super::node_invariant_rows::node_invariant_rows;
use super::is_forbidden_combination::is_forbidden_combination;

/// Build a `MaintenanceScan` by performing bounded reads against the estate
/// coordinator and a deterministic `now` (epoch-seconds). `scan_cap` bounds
/// the drawer health scan.
///
/// Returns `Err(VerbDispatchError)` when a coordinator read fails (a stale
/// handle fails the first one); `MaintenanceSubstrateReader::scan` returns it
/// unchanged.
pub(super) fn build_scan(
    coordinator: &EstateCoordinator,
    handle: &EstateHandle,
    now: i64,
    scan_cap: usize,
) -> Result<MaintenanceScan, VerbDispatchError> {
    // ── Drawer corpus (bounded) ───────────────────────────────────────
    // `all_drawers_bounded` applies the `scan_cap` LIMIT at the storage
    // layer (O(cap) I/O). The result is ordered by `(event_time, content,
    // id)` ascending per the store contract, making the bounded scan
    // deterministic: same estate state + same now → same rows in the same
    // order.
    //
    // B-10a: internal read — trace_limit is NOT set; no recall-trace rows
    // are written. The coordinator's plain `all_drawers_bounded` path
    // enforces this by design.
    let drawers = coordinator.all_drawers_bounded(handle, Some(scan_cap))?;

    let mut forbidden_drawer_ids: Vec<String> = Vec::new();
    let mut aged_active: Vec<AgedRow> = Vec::new();
    let mut aged_tombstoned: Vec<AgedRow> = Vec::new();

    for drawer in &drawers {
        if drawer.tombstoned_at.is_some() {
            // Tombstoned: contribute to the expunge-candidate scan.
            // Age is measured from tombstoned_at (when the soft-delete occurred).
            let tombstone_epoch = drawer.tombstoned_at.unwrap_or(drawer.filed_at);
            let age_seconds = age_seconds_since(now, tombstone_epoch);
            aged_tombstoned.push(AgedRow { id: drawer.id.clone(), age_seconds });
        } else {
            // Live: check Cluster A membership.
            // Decode state from bits 0-5 of adjective_bitmap.
            let state = DrawerState::from_raw(drawer.adjective_bitmap & 0x3F);
            if !state.is_cluster_a() {
                // Non-Cluster-A live rows (Superseded, Decayed, etc.) are not
                // part of the active-drawer health scan.
                continue;
            }

            // Every Cluster-A row, accepted included, is checked for
            // invariant I-3 (secret AND public).
            if is_forbidden_combination(drawer) {
                forbidden_drawer_ids.push(drawer.id.clone());
            }

            // Accepted drawers are left out of the age-based decay scan. An
            // accepted memory is audit-grade, so age alone
            // never proposes decaying it. An explicit decay through the verb
            // surface stays possible. The engine only proposes; no production
            // path applies a decay proposal.
            if state == DrawerState::Accepted {
                continue;
            }

            // The rest of Cluster A: contribute to the decay scan. `now` is
            // epoch-seconds, `filed_at` epoch-ms; see `age_seconds_since`.
            let age_seconds = age_seconds_since(now, drawer.filed_at);
            aged_active.push(AgedRow { id: drawer.id.clone(), age_seconds });
        }
    }

    // ── Reference drift (real reads) ──────────────────────────────────
    // Read all non-tombstoned learned references from the estate. For each,
    // decode the `drift_severity` axis (bits 6–11 of `operational_bitmap`,
    // cookbook §2.4) and map it to a drift fraction in [0, 1]:
    //
    //   DriftSeverity::None     → 0.0  (below default threshold of 0.25)
    //   DriftSeverity::Minor    → 0.25 (at default threshold → proposal)
    //   DriftSeverity::Major    → 0.50
    //   DriftSeverity::Critical → 1.0
    //
    // The key is the reference's row id; the daemon uses it as the proposal
    // target. Tombstoned references are excluded — they are no longer active
    // and their drift state is irrelevant.
    let reference_drift = {
        let refs = coordinator.recall_learned_references(handle)?;
        refs.into_iter()
            .filter(|lr| lr.tombstoned_at.is_none())
            .map(|lr| {
                let severity = lr.drift_severity();
                let drift_fraction = drift_fraction_for_severity(severity);
                DriftRow { key: lr.id.clone(), drift_fraction }
            })
            .collect::<Vec<_>>()
    };

    // ── Audit integrity (real verify) ─────────────────────────────────
    // Replay the estate's audit trail, verify the chain, and surface the
    // ingress-rejected-entry count — all from the SAME replay (read-only).
    // A clean chain with zero rejections emits no proposal; a clean chain
    // WITH rejections (content-hash-mismatched entries dropped before the
    // walk ever saw them) still emits one.
    let audit = {
        let (report, rejected_entry_count) =
            coordinator.verify_audit_chain_with_rejections(handle)?;
        Some(audit_verdict_from_report(&report, rejected_entry_count))
    };

    // ── QID-pending enrichment retry batch ───────────────────────────
    // Filter every drawer in the estate for active (non-tombstoned, Cluster-A)
    // drawers whose enrichment-status field (provenance bits 36-41) equals
    // QidPending (value 1, cookbook §2.5). A fixed window would never reach
    // a pending drawer past it while that many earlier rows exist.
    //
    // The batch is always taken from a full read, never from the bounded
    // `drawers`: a bounded read shorter than the cap does not prove it holds
    // the whole estate, because corrupt rows are dropped after the storage
    // LIMIT. `all_drawers` returns the same (eventTime, content, id) order
    // and skips corrupt rows, so the batch is the first QID_RETRY_SCAN_CAP
    // pending drawers in that order. The read is O(estate) per cycle. The
    // bounded `drawers` still feeds every other scan field.
    //
    // Capped at QID_RETRY_SCAN_CAP rows (defined in `maintenance_cycle`) — the
    // daemon applies the same cap when iterating, but
    // applying it here keeps the result size predictable.
    //
    // Each row carries its id (the stable row identifier), content (the
    // input to `infer_lattice_anchor` on retry), and current provenance
    // (the full bitmap, so the daemon can construct the new value by
    // masking and OR-ing without re-reading).
    //
    // B-10a: internal read — no trace_limit, no recall-trace rows written.
    let qid_source: Vec<Drawer> = coordinator.all_drawers(handle)?;
    let qid_pending_drawers: Vec<crate::maintenance_cycle::QidPendingRow> = {
        const QID_PENDING_VALUE: i64 = 1; // EnrichmentStatus::QidPending raw value
        qid_source
            .iter()
            .filter(|drawer| {
                // Live (non-tombstoned) Cluster-A only, accepted included: the
                // Q-ID retry enriches a row, it does not change its state, so
                // the decay scan's accepted exclusion does not apply here.
                if drawer.tombstoned_at.is_some() {
                    return false;
                }
                let state = DrawerState::from_raw(drawer.adjective_bitmap & 0x3F);
                if !state.is_cluster_a() {
                    return false;
                }
                // Enrichment-status field: provenance bits 36-41 (6-bit field,
                // shift 36). Test for value 1 (QidPending).
                let status_bits = (drawer.provenance >> 36) & 0x3F;
                status_bits == QID_PENDING_VALUE
            })
            .take(crate::maintenance_cycle::QID_RETRY_SCAN_CAP)
            .map(|drawer| crate::maintenance_cycle::QidPendingRow {
                id: drawer.id.clone(),
                content: drawer.content.clone(),
                provenance: drawer.provenance,
            })
            .collect()
    };

    let node_invariant_rows = node_invariant_rows(&drawers);

    Ok(MaintenanceScan {
        audit,
        forbidden_drawer_ids,
        aged_active,
        aged_tombstoned,
        reference_drift,
        qid_pending_drawers,
        node_invariant_rows,
    })
}
