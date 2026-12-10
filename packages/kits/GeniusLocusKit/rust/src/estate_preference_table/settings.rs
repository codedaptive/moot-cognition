// EstatePreferenceTable: the estate settings' reads and writes.

use std::collections::BTreeMap;

use persistence_kit::{Column, StorageError, StoragePredicate, TypedValue};

use super::{EstatePreferenceTable, EstateSettingError, EstateSettingKeys};

impl EstatePreferenceTable {
    /// One setting's value, `None` when unset, when the table is absent, or
    /// when `key` is not an estate setting (the read is guarded as the write
    /// is, so it never returns a Jev, closed or level row).
    pub fn setting(&self, key: &str) -> Result<Option<String>, StorageError> {
        if !EstateSettingKeys::contains(key) || !self.exists()? {
            return Ok(None);
        }
        let predicate = StoragePredicate::Eq(Column::new(Self::TABLE_NAME, "key"), TypedValue::Text(key.to_string()));
        let rows = self.storage.row_store().query(Self::TABLE_NAME, Some(&predicate), &[], None, None)?;
        Ok(match rows.first().and_then(|found| found.get("value")) {
            Some(TypedValue::Text(value)) => Some(value.clone()),
            _ => None,
        })
    }

    /// Whether the table holds a row under `key`, whatever its value decodes to
    /// (a row sealed under another key ID, or one this posture cannot open,
    /// still counts). The upgrade fold and the seed capsules keep such a row rather than writing
    /// over it.
    pub fn holds_row(&self, key: &str) -> Result<bool, StorageError> {
        if !self.exists()? {
            return Ok(false);
        }
        let predicate = StoragePredicate::Eq(Column::new(Self::TABLE_NAME, "key"), TypedValue::Text(key.to_string()));
        Ok(!self.storage.row_store().query(Self::TABLE_NAME, Some(&predicate), &[], None, None)?.is_empty())
    }

    /// Every setting row of the family `prefix`, by key; empty when the table
    /// is absent or when `prefix` is not one of `EstateSettingKeys::PREFIXES`
    /// (so no other row family can be listed through it).
    pub fn settings(&self, prefix: &str) -> Result<BTreeMap<String, String>, StorageError> {
        let mut out = BTreeMap::new();
        if !EstateSettingKeys::PREFIXES.contains(&prefix) || !self.exists()? {
            return Ok(out);
        }
        for row in self.storage.row_store().query(Self::TABLE_NAME, None, &[], None, None)? {
            if let (Some(TypedValue::Text(key)), Some(TypedValue::Text(value))) = (row.get("key"), row.get("value")) {
                if EstateSettingKeys::contains(key) && key.starts_with(prefix) {
                    out.insert(key.clone(), value.clone());
                }
            }
        }
        Ok(out)
    }

    /// Set the setting `key` to `value`, creating the table when absent.
    /// `now_ms` stamps `updated_at`. A key outside [`EstateSettingKeys`] is
    /// refused with nothing written. A storage primitive: it checks the key,
    /// not the value, and bumps no recall generation. The product writers are
    /// the coordinator verbs (`provision_preference`,
    /// `provision_fact_confidence_floor`, `provision_modes_config`, the
    /// preferred-worker setters) and the upgrade fold.
    pub fn set_setting(&self, key: &str, value: &str, now_ms: i64) -> Result<(), EstateSettingError> {
        self.set_settings(&[(key.to_string(), value.to_string())], now_ms)
    }

    /// Set several settings in one transaction, creating the table when
    /// absent. The first key outside [`EstateSettingKeys`] is refused with
    /// nothing written.
    pub fn set_settings(&self, rows: &[(String, String)], now_ms: i64) -> Result<(), EstateSettingError> {
        if let Some((refused, _)) = rows.iter().find(|(key, _)| !EstateSettingKeys::contains(key)) {
            return Err(EstateSettingError::NotASetting(refused.clone()));
        }
        self.write(rows, now_ms).map_err(|e| EstateSettingError::Storage(format!("{e:?}")))
    }
}
