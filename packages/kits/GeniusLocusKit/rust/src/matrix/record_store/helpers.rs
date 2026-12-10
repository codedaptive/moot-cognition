// matrix/record_store/helpers.rs — row-value builders, column readers,
// predicates and the matrix error helpers the record store's pieces share.

use persistence_kit::*;
use std::collections::BTreeMap;
use std::sync::atomic::{AtomicBool, Ordering};

pub(super) type Values = BTreeMap<String, TypedValue>;
pub(crate) fn fail(reason: impl Into<String>) -> StorageError {
    StorageError::BackendError {
        underlying: format!("matrix: {}", reason.into()),
    }
}
pub(crate) fn check_cancel(cancel: &AtomicBool) -> StorageResult<()> {
    if cancel.load(Ordering::Acquire) {
        Err(fail("cancelled"))
    } else {
        Ok(())
    }
}
pub(super) fn values<const N: usize>(pairs: [(&str, TypedValue); N]) -> Values {
    pairs.into_iter().map(|(k, v)| (k.to_owned(), v)).collect()
}
pub(super) fn text(s: impl Into<String>) -> TypedValue {
    TypedValue::Text(s.into())
}
pub(super) fn integer(v: &Values, key: &str) -> StorageResult<i64> {
    match v.get(key) {
        Some(TypedValue::Int(n)) => Ok(*n),
        _ => Err(fail(format!("invalid {key}"))),
    }
}
pub(super) fn watermark(v: &Values, prefix: &str) -> StorageResult<substrate_types::hlc::HLC> {
    Ok(substrate_types::hlc::HLC::new(
        integer(v, &format!("{prefix}_physical_ms"))?,
        i32::try_from(integer(v, &format!("{prefix}_logical"))?)
            .map_err(|_| fail("invalid logical cursor"))?,
        i32::try_from(integer(v, &format!("{prefix}_node"))?)
            .map_err(|_| fail("invalid node cursor"))?,
    ))
}
pub(super) fn estate(table: &str, id: &str) -> StoragePredicate {
    StoragePredicate::Eq(Column::new(table, "estate_id"), text(id.to_lowercase()))
}
pub(super) fn generation(table: &str, id: &str, gen: &str) -> StoragePredicate {
    StoragePredicate::And(vec![
        estate(table, id),
        StoragePredicate::Eq(Column::new(table, "generation"), text(gen)),
    ])
}
pub(super) fn upsert(rows: &dyn RowStore, table: &str, v: Values, key: &[&str]) -> StorageResult<()> {
    rows.upsert(
        table,
        v,
        &key.iter().map(|s| s.to_string()).collect::<Vec<_>>(),
    )
    .map(|_| ())
}
