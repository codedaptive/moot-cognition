//! `migrate_fact_derivations`: installs the derivation and binding schemas and stamps 1.11.

use std::sync::Arc;
use persistence_kit::Storage;
use genius_locus_kit::derivations::DerivationStore;
use genius_locus_kit::estate_format::{EstateFormatStore, EstateFormatVersion};
use genius_locus_kit::hydration::pre_p06_composite_schema;
use locus_kit::fact_derivation_binding::FactDerivationBindingStore;

use super::FactDerivationMigrationError;

pub fn migrate_fact_derivations(
    storage: Arc<dyn Storage>, now_millis: i64,
) -> Result<(), FactDerivationMigrationError> {
    let format = EstateFormatStore::new(Arc::clone(&storage));
    let found = format.read_if_present()
        .map_err(|error| FactDerivationMigrationError::Storage(format!("read format: {error:?}")))?;
    match found {
        Some(EstateFormatVersion::V1_11) => return Ok(()),
        Some(EstateFormatVersion::V1_10) => {}
        other => return Err(FactDerivationMigrationError::UnsupportedFormat(other)),
    }

    // The existing PersistenceKit migration elevator owns each schema ledger
    // step. All three calls are retry-safe; none rewrites old fact records.
    let derivations = DerivationStore::schema_declaration();
    let bindings = FactDerivationBindingStore::schema_declaration();
    storage.migrate(&derivations)
        .map_err(|error| FactDerivationMigrationError::Storage(format!("derivations: {error:?}")))?;
    storage.migrate(&bindings)
        .map_err(|error| FactDerivationMigrationError::Storage(format!("bindings: {error:?}")))?;
    storage.migrate(&genius_locus_kit::hydration::historical_migration_schema(pre_p06_composite_schema()))
        .map_err(|error| FactDerivationMigrationError::Storage(format!("composite: {error:?}")))?;

    let derivation_version = storage.current_schema_version_for(&derivations.kit_id)
        .map_err(|error| FactDerivationMigrationError::Storage(format!("derivation version: {error:?}")))?;
    let binding_version = storage.current_schema_version_for(&bindings.kit_id)
        .map_err(|error| FactDerivationMigrationError::Storage(format!("binding version: {error:?}")))?;
    if derivation_version < derivations.version || binding_version < bindings.version {
        return Err(FactDerivationMigrationError::IncompleteSchema);
    }
    for table in ["derivation_results", "derivation_result_parts",
                  "derivation_acceptance", "fact_derivation_bindings"] {
        storage.row_store().count(table, None)
            .map_err(|error| FactDerivationMigrationError::Storage(format!("{table}: {error:?}")))?;
    }
    // The 1.11 format stamp is the last write, after physical validation.
    format.stamp(EstateFormatVersion::V1_11, now_millis)
        .map_err(|error| FactDerivationMigrationError::Storage(format!("stamp: {error:?}")))
}
