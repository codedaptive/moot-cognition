// EstatePreferenceTable: the settings-import marker, the one import, and the shared upsert.

use std::collections::BTreeMap;

use persistence_kit::{Column, IsolationLevel, StorageError, StoragePredicate, TypedValue};

use super::{EstatePreferenceRow, EstatePreferenceTable, JevJudgeSettingError};

impl EstatePreferenceTable {
    /// The marker row recording that this estate took the settings file's
    /// moved values once (`preference_table_migration`), or was born after
    /// the move and never read them (provision writes it). It names no
    /// [`EstatePreferenceRow`], so `values()` skips it.
    pub const SETTINGS_IMPORTED_KEY: &'static str = "preferences.settings_imported";

    /// Whether the estate already took the settings file's values (or never
    /// needs them).
    pub fn settings_imported(&self) -> Result<bool, StorageError> {
        if !self.exists()? {
            return Ok(false);
        }
        let key = StoragePredicate::Eq(Column::new(Self::TABLE_NAME, "key"), TypedValue::Text(Self::SETTINGS_IMPORTED_KEY.into()));
        Ok(!self.storage.row_store().query(Self::TABLE_NAME, Some(&key), &[], None, None)?.is_empty())
    }

    /// Write `rows` and the import marker in one transaction, creating the
    /// table when absent: the upgrade's one copy, never repeated.
    /// A Jev row is refused with nothing written.
    pub fn import_settings(&self, rows: &[(EstatePreferenceRow, String)], now_ms: i64) -> Result<(), StorageError> {
        if rows.iter().any(|(row, _)| EstatePreferenceRow::JEV_ROWS.contains(row)) {
            return Err(StorageError::InvalidQuery { detail: JevJudgeSettingError::JevRowNeedsJevSetter.to_string() });
        }
        let mut rows: Vec<(String, String)> = rows.iter().map(|(row, value)| (row.as_str().to_string(), value.clone())).collect();
        rows.push((Self::SETTINGS_IMPORTED_KEY.to_string(), "1".to_string()));
        self.write(&rows, now_ms)
    }

    /// Record that the estate needs no settings import (a new estate).
    pub fn mark_settings_imported(&self, now_ms: i64) -> Result<(), StorageError> {
        self.write(&[(Self::SETTINGS_IMPORTED_KEY.to_string(), "1".to_string())], now_ms)
    }

    /// Upsert `rows` by key in one transaction, creating the table when absent.
    pub(super) fn write(&self, rows: &[(String, String)], now_ms: i64) -> Result<(), StorageError> {
        self.ensure()?;
        let stamp = persistence_kit::timestamp::format_iso8601_whole_seconds(now_ms);
        self.storage.transaction(IsolationLevel::Serializable, &mut |transaction| {
            for (key, value) in rows {
                transaction.row_store().upsert(
                    Self::TABLE_NAME,
                    BTreeMap::from([
                        ("key".to_string(), TypedValue::Text(key.clone())),
                        ("value".to_string(), TypedValue::Text(value.clone())),
                        ("updated_at".to_string(), TypedValue::Text(stamp.clone())),
                    ]),
                    &["key".to_string()],
                )?;
            }
            Ok(())
        })
    }
}
