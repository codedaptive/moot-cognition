// moved_values.rs: reads the moved preference values from the settings config.json.

use std::collections::BTreeMap;
use std::path::Path;

use crate::estate_preference_table::EstatePreferenceRow;

use super::PreferenceTableMigrationError;

/// The moved values `settings_dir/config.json` holds, by row; empty when the
/// file, a section or a key is absent.
pub fn moved_values(settings_dir: &Path) -> Result<BTreeMap<EstatePreferenceRow, String>, PreferenceTableMigrationError> {
    let bytes = match std::fs::read(settings_dir.join("config.json")) {
        Ok(bytes) => bytes,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok(BTreeMap::new()),
        Err(_) => return Err(PreferenceTableMigrationError::Unreadable),
    };
    // Well formed and parsed before the repeat check, the readers' order.
    if !fact_extraction_kit::json_is_well_formed(&bytes) {
        return Err(PreferenceTableMigrationError::NotAnObject);
    }
    let root: serde_json::Value = serde_json::from_slice(&bytes).map_err(|_| PreferenceTableMigrationError::NotAnObject)?;
    if fact_extraction_kit::json_has_duplicate_keys(&bytes) {
        return Err(PreferenceTableMigrationError::RepeatsAKey);
    }
    let root = root.as_object().ok_or(PreferenceTableMigrationError::NotAnObject)?;
    let mut values = BTreeMap::new();
    for (row, section, key) in EstatePreferenceRow::MOVED_FROM_SETTINGS {
        let Some(raw_section) = root.get(section) else { continue };
        let section_object = raw_section
            .as_object()
            .ok_or_else(|| PreferenceTableMigrationError::SectionNotAnObject(section.to_string()))?;
        let Some(raw) = section_object.get(key) else { continue };
        let text = raw.as_str().ok_or_else(|| PreferenceTableMigrationError::NotAString(row.as_str().to_string()))?;
        values.insert(row, text.to_string());
    }
    Ok(values)
}
