// matrix/record_store/string.rs — reads a required text column from a row's
// values.

use persistence_kit::*;

use crate::matrix::record_store::helpers::{fail, Values};

pub fn string(v: &Values, key: &str) -> StorageResult<String> {
    match v.get(key) {
        Some(TypedValue::Text(s)) => Ok(s.clone()),
        _ => Err(fail(format!("invalid {key}"))),
    }
}
