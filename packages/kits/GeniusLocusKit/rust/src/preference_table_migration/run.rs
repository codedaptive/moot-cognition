// run.rs: runs the preference table migration step for one estate.

use std::path::Path;

use crate::estate_preference_table::{EstatePreferenceRow, EstatePreferenceTable};

use super::{import_into, moved_values, PreferenceTableMigrationError, PreferenceTableMigrationReport};

/// Run the step for one estate: copy the moved values into `table`, then
/// remove them from the file when `may_remove_from_settings` agrees. `now_ms`
/// stamps the copied rows.
pub fn run(
    settings_dir: &Path,
    table: &EstatePreferenceTable,
    now_ms: i64,
    may_remove_from_settings: &mut dyn FnMut() -> bool,
) -> Result<PreferenceTableMigrationReport, PreferenceTableMigrationError> {
    let storage = |error: persistence_kit::StorageError| PreferenceTableMigrationError::Storage(format!("{error:?}"));
    let values = moved_values(settings_dir)?;
    let copied = import_into(table, &values, now_ms).map_err(storage)?;
    let found: Vec<EstatePreferenceRow> = EstatePreferenceRow::MOVED_FROM_SETTINGS
        .iter()
        .map(|(row, _, _)| *row)
        .filter(|row| values.contains_key(row))
        .collect();
    if found.is_empty() {
        return Ok(PreferenceTableMigrationReport { copied, ..Default::default() });
    }
    if !may_remove_from_settings() {
        return Ok(PreferenceTableMigrationReport { found, copied, removed_from_settings: false });
    }
    let mut by_section: Vec<(&str, Vec<&str>)> = Vec::new();
    for (row, section, key) in EstatePreferenceRow::MOVED_FROM_SETTINGS {
        if !values.contains_key(&row) {
            continue;
        }
        match by_section.iter_mut().find(|(name, _)| *name == section) {
            Some((_, keys)) => keys.push(key),
            None => by_section.push((section, vec![key])),
        }
    }
    for (section, keys) in by_section {
        moot_product_identity::settings::remove_values(settings_dir, section, &keys)
            .map_err(PreferenceTableMigrationError::Unwritten)?;
    }
    Ok(PreferenceTableMigrationReport { found, copied, removed_from_settings: true })
}
