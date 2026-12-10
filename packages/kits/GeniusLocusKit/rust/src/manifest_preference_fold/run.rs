// run.rs: folds an estate's manifest settings into its preferences table.

use persistence_kit::Storage;

use crate::estate_preference_table::{EstatePreferenceTable, EstateSettingKeys};

use super::ManifestPreferenceFoldReport;

/// Fold the manifest settings of the estate in `storage` into `table` (the
/// same estate's preferences table). `now_ms` stamps the copied rows.
///
/// On an error: when the table write fails the manifest is unchanged; when
/// the removal fails the table already holds every value and the manifest
/// still holds the rows. The error text names the failing stage.
pub fn run(storage: &dyn Storage, table: &EstatePreferenceTable, now_ms: i64) -> Result<ManifestPreferenceFoldReport, String> {
    let held = locus_kit::manifest_rows::values(storage, &EstateSettingKeys::contains)
        .map_err(|e| format!("estate manifest read failed: {e:?}"))?;
    if held.is_empty() {
        return Ok(ManifestPreferenceFoldReport::default());
    }
    // BTreeMap keys iterate sorted.
    let found: Vec<String> = held.keys().cloned().collect();
    let mut to_copy: Vec<(String, String)> = Vec::new();
    for (key, value) in &held {
        let present = table.holds_row(key).map_err(|e| format!("preference table read failed: {e:?}"))?;
        if !present {
            to_copy.push((key.clone(), value.clone()));
        }
    }
    if !to_copy.is_empty() {
        table.set_settings(&to_copy, now_ms).map_err(|e| format!("preference table write failed: {e}"))?;
    }
    locus_kit::manifest_rows::remove(storage, &found).map_err(|e| format!("estate manifest removal failed: {e:?}"))?;
    Ok(ManifestPreferenceFoldReport { found, copied: to_copy.into_iter().map(|(key, _)| key).collect() })
}
