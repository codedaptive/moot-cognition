// read_if_present.rs: reads the estate-format stamp without creating the table or writing.

use persistence_kit::{Column, Storage, StoragePredicate, TypedValue};

use crate::estate_format::{EstateFormatError, EstateFormatStore, EstateFormatVersion};

impl EstateFormatStore {
    /// Read without creating the table, and without any write. The format
    /// table's declaration is registered first (`open_existing`: no DDL, no
    /// ledger or audit row), at the version the ledger records, so the singleton
    /// is read and decoded by its declared types on every storage instance, a
    /// reopened one included. With zero schema registration, an absent or
    /// unreadable table, or a missing singleton row, means unstamped (`None`).
    /// A registered table whose declaration does not validate, whose query
    /// fails, or whose singleton row is missing is a `Storage` error: corruption
    /// or backend failure, not unstamped. A readable singleton's major and minor
    /// must be integers in the inclusive `0..=u32::MAX` range, whether or not the
    /// table is registered; out-of-range components are a `Storage` error (SPEC B-17).
    ///
    /// `None` says only that no stamp row is there. It does not say the
    /// database is new: an initialized database whose stamp row is missing
    /// reads `None` too (S-195 item 5). Whether a database is new is decided
    /// by `estate_database_classifier`, from the tables and the PersistenceKit ledger, before
    /// any store opens on it.
    pub fn read_if_present(&self) -> Result<Option<EstateFormatVersion>, EstateFormatError> {
        Self::read_if_present_on(self.storage.as_ref())
    }

    /// `read_if_present` on a borrowed storage, for the classifier, which
    /// holds `&dyn Storage` rather than an `Arc`.
    pub(crate) fn read_if_present_on(
        storage: &dyn Storage,
    ) -> Result<Option<EstateFormatVersion>, EstateFormatError> {
        let registered = storage
            .current_schema_version_for("GLKEstateFormat")
            .map_err(|error| EstateFormatError::Storage(format!("{error:?}")))?;
        match storage.open_existing(&Self::declaration_at_ledger(registered)) {
            Ok(()) => {}
            // Unregistered: an absent table (or one that does not validate) is
            // the unstamped case B-17 names, never a storage failure.
            Err(_) if registered == 0 => return Ok(None),
            Err(error) => return Err(EstateFormatError::Storage(format!("{error:?}"))),
        }
        let rows = match storage.row_store().query(
            "glk_estate_format",
            Some(&StoragePredicate::Eq(
                Column::new("glk_estate_format", "id"),
                TypedValue::Text(Self::SINGLETON_ID.to_string()),
            )),
            &[],
            Some(1),
            None,
        ) {
            Ok(rows) => rows,
            Err(_) if registered == 0 => return Ok(None),
            Err(error) => return Err(EstateFormatError::Storage(format!("{error:?}"))),
        };
        let Some(row) = rows.first() else {
            if registered == 0 {
                return Ok(None);
            }
            return Err(EstateFormatError::Storage(
                "registered singleton row is missing".to_string(),
            ));
        };
        let major = match row.get("major") {
            Some(TypedValue::Int(value)) => *value,
            _ => {
                return Err(EstateFormatError::Storage(
                    "registered singleton major is malformed".to_string(),
                ))
            }
        };
        let minor = match row.get("minor") {
            Some(TypedValue::Int(value)) => *value,
            _ => {
                return Err(EstateFormatError::Storage(
                    "registered singleton minor is malformed".to_string(),
                ))
            }
        };
        Ok(Some(EstateFormatVersion {
            major: u32::try_from(major).map_err(|_| {
                EstateFormatError::Storage("estate-format major out of range".to_string())
            })?,
            minor: u32::try_from(minor).map_err(|_| {
                EstateFormatError::Storage("estate-format minor out of range".to_string())
            })?,
        }))
    }
}
