// import_into.rs: copies the moved values into a preferences table once.

use std::collections::BTreeMap;

use crate::estate_preference_table::{EstatePreferenceRow, EstatePreferenceTable};

/// Copy `values` into `table` once: the rows it does not hold, with the import
/// marker, in one transaction; nothing when the table holds the marker.
/// Returns the rows copied, in `MOVED_FROM_SETTINGS` order.
pub fn import_into(
    table: &EstatePreferenceTable,
    values: &BTreeMap<EstatePreferenceRow, String>,
    now_ms: i64,
) -> Result<Vec<EstatePreferenceRow>, persistence_kit::StorageError> {
    if table.settings_imported()? {
        return Ok(Vec::new());
    }
    let held = table.values()?;
    let copied: Vec<EstatePreferenceRow> = EstatePreferenceRow::MOVED_FROM_SETTINGS
        .iter()
        .map(|(row, _, _)| *row)
        .filter(|row| values.contains_key(row) && !held.contains_key(row))
        .collect();
    let rows: Vec<(EstatePreferenceRow, String)> = copied.iter().map(|row| (*row, values[row].clone())).collect();
    table.import_settings(&rows, now_ms)?;
    Ok(copied)
}
