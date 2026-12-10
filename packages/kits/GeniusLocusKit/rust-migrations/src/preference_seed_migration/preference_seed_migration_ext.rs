// The preference-seed capsule's entry point on the coordinator.

use genius_locus_kit::coordinator::EstateCoordinator;
use genius_locus_kit::estate_format::{EstateFormatStore, EstateFormatVersion};
use genius_locus_kit::estate_preference::EstatePreferenceValue;
use genius_locus_kit::handle::EstateHandle;
use std::sync::Arc;

use super::{preference_seed_keys, recall_ratings_schema_declaration, PreferenceSeedMigrationError};

pub trait PreferenceSeedMigrationExt {
    /// Run the GLK 1.8 → 1.9 preference-seed migration for an estate.
    ///
    /// Writes `"on"` to the preferences table for each of the five seeded
    /// preference keys that neither the table nor the manifest holds (the on-by-default seed),
    /// creates the `recall_ratings` table when absent, then stamps the
    /// estate format V1_9.
    ///
    /// Safe to call on any estate at V1_8 or later: an estate that already
    /// carries a value for a key keeps it, the table creation is a no-op once
    /// the table exists, and the stamp is a no-op when the estate is already
    /// at V1_9.
    fn run_preference_seed_migration(
        &self,
        handle: &EstateHandle,
        now_millis: i64,
    ) -> Result<(), PreferenceSeedMigrationError>;
}

impl PreferenceSeedMigrationExt for EstateCoordinator {
    fn run_preference_seed_migration(
        &self,
        handle: &EstateHandle,
        now_millis: i64,
    ) -> Result<(), PreferenceSeedMigrationError> {
        let storage = self.migration_storage(handle).ok_or_else(|| {
            PreferenceSeedMigrationError::StorageUnavailable {
                reason: "no storage registered for estate".to_string(),
            }
        })?;

        // Step 1: seed each key as "on" in the preferences table only when
        // neither the table nor the estate manifest holds it. An estate that
        // already carries a value — including "off" — keeps it. A value an
        // older build left in the manifest counts as held: the upgrade's
        // manifest fold carries it into the table after this step and keeps a
        // value the table already holds, so a seed written first would
        // override the user's stored choice. The reads must propagate errors:
        // collapsing a storage failure into None would silently write "on"
        // over an estate that holds "off".
        let estate = self.estate_for(handle).map_err(|e| {
            PreferenceSeedMigrationError::StorageUnavailable {
                reason: format!("estate not open: {e:?}"),
            }
        })?;
        let table = self.preference_table(handle).map_err(|e| PreferenceSeedMigrationError::StorageUnavailable {
            reason: format!("preferences table unavailable: {e:?}"),
        })?;
        for key in preference_seed_keys() {
            let read_failed = |e: String| PreferenceSeedMigrationError::StorageUnavailable {
                reason: format!("{} key read failed: {e}", key.as_str()),
            };
            // A table row counts as held whether or not its value reads.
            let held = table.holds_row(key.as_str()).map_err(|e| read_failed(format!("{e:?}")))?
                || estate.meta(key.as_str()).map_err(|e| read_failed(format!("{e:?}")))?.is_some();
            if !held {
                self.provision_preference(handle, key, EstatePreferenceValue::On, now_millis)
                    .map_err(|e| PreferenceSeedMigrationError::SettingWriteFailed {
                        reason: format!("{}: {e:?}", key.as_str()),
                    })?;
            }
        }

        // Step 2: the rating table. The schema ladder creates it when absent
        // and leaves it untouched when the ledger already records version 1.
        storage
            .migrate(&recall_ratings_schema_declaration())
            .map_err(|e| PreferenceSeedMigrationError::TableCreateFailed {
                reason: format!("{e:?}"),
            })?;

        // Step 3: advance the estate format to V1_9.
        EstateFormatStore::new(Arc::clone(&storage))
            .stamp(EstateFormatVersion::V1_9, now_millis)
            .map_err(|e| PreferenceSeedMigrationError::StampFailed {
                reason: format!("{e:?}"),
            })
    }
}
