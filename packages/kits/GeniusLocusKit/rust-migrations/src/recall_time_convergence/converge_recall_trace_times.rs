//! `converge_recall_trace_times`: rewrites whole-second `recalledAt` texts in the millisecond form.

use std::collections::BTreeMap;
use std::sync::Arc;

use persistence_kit::{BackendConfiguration, Column, Storage, StoragePredicate, TypedValue};

use super::{RecallTimeConvergenceError, RecallTimeConvergenceReport};

const TABLE: &str = "recall_trace";
const COLUMN: &str = "recalledAt";
/// `_` matches exactly one character (and LIKE ignores ASCII case), so this
/// matches every twenty-character text of the whole-second shape, refused
/// spellings included, and never the twenty-four-character millisecond form.
const WHOLE_SECOND_SHAPE: &str = "____-__-__T__:__:__Z";

fn failure(e: impl std::fmt::Debug) -> RecallTimeConvergenceError {
    RecallTimeConvergenceError::Storage(format!("{e:?}"))
}

/// Rewrites every whole-second `recall_trace.recalledAt` of a SQLite estate in
/// the millisecond form. `storage` must not have been opened with the LocusKit
/// schema (see the module doc). Idempotent. An estate without the LocusKit
/// schema, or on another backend, has nothing to do.
pub fn converge_recall_trace_times(storage: Arc<dyn Storage>)
    -> Result<RecallTimeConvergenceReport, RecallTimeConvergenceError> {
    let mut report = RecallTimeConvergenceReport::default();
    if !matches!(storage.configuration().backend, BackendConfiguration::Sqlite { .. }) {
        return Ok(report);
    }
    if storage.current_schema_version_for(locus_kit::schema::KIT_ID).map_err(failure)? == 0 {
        return Ok(report);
    }
    let rows = storage.row_store();
    report.examined = rows.count(TABLE, None).map_err(failure)?;
    let stale = rows
        .query(TABLE, Some(&StoragePredicate::LikePattern(Column::new(TABLE, COLUMN), WHOLE_SECOND_SHAPE.into(), None)),
            &[], None, None)
        .map_err(failure)?;
    for row in &stale {
        let Some(TypedValue::Text(id)) = row.get("id") else {
            return Err(RecallTimeConvergenceError::Storage(format!("recall_trace row without a text id: {row:?}")));
        };
        let instant = match row.get(COLUMN) {
            Some(TypedValue::Text(text)) => persistence_kit::timestamp::parse_iso8601(text),
            Some(TypedValue::Timestamp(_)) => return Err(RecallTimeConvergenceError::SchemaOpenedStorage),
            _ => None,
        };
        let Some(ms) = instant else {
            report.unreadable += 1;
            continue;
        };
        rows.update(TABLE, BTreeMap::from([(COLUMN.to_string(), TypedValue::Timestamp(ms))]),
            &StoragePredicate::Eq(Column::new(TABLE, "id"), TypedValue::Text(id.clone())))
            .map_err(failure)?;
        report.rewritten += 1;
    }
    Ok(report)
}
