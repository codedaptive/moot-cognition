// The 1.9 -> 1.10 matrix-records upgrade.

use genius_locus_kit::{
    estate_format::{EstateFormatStore, EstateFormatVersion},
    matrix::{MatrixRecordStore, MatrixRefreshLimits, MatrixRefreshWorker},
};
use persistence_kit::*;
use std::sync::{atomic::AtomicBool, Arc};

use super::failure::failure;
use super::{decode_legacy_calibration, legacy_matrix_schema, retired_matrix_schema};

/// Caller owns exclusive access. Interrupted rebuilds restart from authoritative
/// audit rows; completed rebuilds resume at physical reclamation.
/// Run the 1.9 → 1.10 matrix-records upgrade. Returns `true` when a legacy
/// snapshot blob was found and retired (actual data migration occurred);
/// returns `false` for a no-op pass that only stamps the new format. The
/// caller may discard the bool when it does not track migration state.
///
/// `limits` is a floor, not the working budget. The 1,000,000-per-field
/// defaults in `MatrixRefreshLimits` are sized for the live resident's refresh
/// admission gate and stay unchanged there. This is a one-time, quiesced,
/// offline rebuild: the caller holds exclusive estate access for the whole
/// operation. An estate whose audit log or drawer count already exceeds the
/// default must still migrate, rather than refuse and strand at v1.9. Before
/// calling the worker, this counts the estate's audit-event and source-row
/// totals and widens `limits` to cover them. `cells` has no cheap exact count
/// (the worker computes it), so it is bounded by a generous multiple of the two
/// counts that do have a cheap COUNT(*). The F/O/C/T maps are keyed by field-
/// and row-pairs that co-occur within the audit trail, not by the full
/// cross-product of rows, so a small constant factor over (audit events +
/// source rows) covers real corpora.
///
/// Security scanners flag this as memory amplification. The flag is accepted.
/// The counts come from the estate, the estate grows through ordinary writes,
/// and a large estate holds its whole audit log in memory during the upgrade
/// with no absolute ceiling. The estate is the operator's own data and the
/// upgrade is the operator's own action. A fixed cap would refuse to migrate a
/// real estate and strand it at v1.9.
/// Do not reintroduce a fixed limit to satisfy a scanner.
pub fn migrate_matrix_records(
    storage: Arc<dyn Storage>,
    id: &str,
    now_millis: i64,
    requested_limits: MatrixRefreshLimits,
) -> StorageResult<bool> {
    let audit_row_count = storage.audit_log().count()?;
    let source_row_count = storage.row_store().count("drawers", None)?;
    let limits = MatrixRefreshLimits {
        audit_events: requested_limits.audit_events.max(audit_row_count),
        cells: requested_limits
            .cells
            .max((audit_row_count + source_row_count).saturating_mul(8)),
        source_rows: requested_limits.source_rows.max(source_row_count),
    };
    let format = EstateFormatStore::new(storage.clone());
    let found = format
        .read_if_present()
        .map_err(|e| failure(format!("{e:?}")))?;
    if found.is_some_and(|f| f > EstateFormatVersion::V1_10) {
        return Err(failure("newer estate format"));
    }
    if found == Some(EstateFormatVersion::V1_10) {
        return Ok(false);
    }
    let mut did_migrate = false;
    let store = MatrixRecordStore::new(storage.clone());
    store.prepare()?;
    let mut phase = store
        .state(id)?
        .and_then(|r| match r.get("migration_phase") {
            Some(TypedValue::Text(p)) => Some(p.clone()),
            _ => None,
        });
    if (phase.as_deref() != Some("reclaimPending") && phase.as_deref() != Some("complete"))
        || store.active_generation(id)?.is_none()
    {
        if storage.current_schema_version_for("GeniusLocusKitMatrix")? < 2 {
            storage.migrate(&legacy_matrix_schema())?;
            let rows = storage
                .row_store()
                .query("matrix_snapshot", None, &[], Some(2), None)?;
            if rows.len() > 1 {
                return Err(failure("legacy table has multiple estates"));
            }
            if let Some(row) = rows.first() {
                if !matches!(row.get("estate_id"),Some(TypedValue::Text(owner)) if owner.eq_ignore_ascii_case(id))
                {
                    return Err(failure("legacy estate ownership mismatch"));
                }
                let bytes = match row.get("snapshot") {
                    Some(TypedValue::Blob(b)) => b,
                    _ => return Err(failure("invalid legacy payload")),
                };
                let calibration = decode_legacy_calibration(bytes)?;
                for model in calibration.curves.keys() {
                    store.save_calibration(id, &calibration, model)?;
                }
                if store.load_calibration(id)? != calibration {
                    return Err(failure("calibration verification failed; legacy retained"));
                }
                // A legacy blob was found and its calibration extracted; this
                // pass migrated real data.
                did_migrate = true;
            }
            store.set_migration(id, "rebuilding", 0)?;
            storage.migrate(&retired_matrix_schema())?;
        }
        store.invalidate(id)?;
        let worker = MatrixRefreshWorker::new(storage.clone(), id.into(), None, false);
        let result = worker
            .request(now_millis, limits, false)
            .and_then(|(_, ticket)| {
                ticket
                    .wait()
                    .map_err(failure)
                    .and_then(|v| v.ok_or_else(|| failure("rebuild produced no result")))
            });
        worker.close();
        let rebuilt = result?;
        if store.load(id, limits.cells)?.as_ref() != Some(rebuilt.as_ref()) {
            return Err(failure("rebuilt matrix verification failed"));
        }
        let active = store.active_generation(id)?.into_iter().collect();
        store.prune(id, &active, &AtomicBool::new(false))?;
        store.set_migration(id, "reclaimPending", 0)?;
        phase = Some("reclaimPending".into());
    }
    if phase.as_deref() != Some("complete") {
        let report = storage.perform_maintenance(None, None).map_err(failure)?;
        if report.backend == "unsupported" || (report.backend == "sqlite" && !report.performed) {
            return Err(failure("physical reclamation unavailable"));
        }
        store.set_migration(id, "complete", report.reclaimed_bytes)?;
    }
    format
        .stamp(EstateFormatVersion::V1_10, now_millis)
        .map_err(|e| failure(format!("{e:?}")))?;
    Ok(did_migrate)
}
