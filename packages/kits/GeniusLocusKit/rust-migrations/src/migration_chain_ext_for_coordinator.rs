// The coordinator's implementation of the migration chain entry points.

use genius_locus_kit::estate_format::{EstateFormatStore, EstateFormatVersion};
use std::sync::Arc;

use crate::run_compiled_chain::run_compiled_chain;
use crate::{compiled_floor, MigrationChainError, MigrationChainExt, MigrationChainReport};

impl MigrationChainExt for genius_locus_kit::coordinator::EstateCoordinator {
    fn run_migration_chain(
        &mut self,
        handle: &genius_locus_kit::handle::EstateHandle,
        now_millis: i64,
        models: Vec<corpus_kit::EmbeddingModelConfig>,
    ) -> Result<MigrationChainReport, MigrationChainError> {
        let storage = self.migration_storage(handle).ok_or_else(|| MigrationChainError::Storage("no storage registered".into()))?;
        if EstateFormatStore::new(storage).read_if_present()?.is_some_and(|f| f < EstateFormatVersion::CURRENT) {
            return Err(MigrationChainError::OfflineUpgradeRequired);
        }
        self.run_offline_migration_chain(handle, now_millis, models)
    }

    fn run_offline_migration_chain(
        &mut self,
        handle: &genius_locus_kit::handle::EstateHandle,
        now_millis: i64,
        models: Vec<corpus_kit::EmbeddingModelConfig>,
    ) -> Result<MigrationChainReport, MigrationChainError> {
        let storage = self.migration_storage(handle).ok_or_else(|| {
            MigrationChainError::Storage("no storage registered for estate".to_string())
        })?;
        let format_store = EstateFormatStore::new(Arc::clone(&storage));
        let found = match format_store.read_if_present()? {
            Some(found) => found,
            // No stamp, and no proof that the database was new: an initialized
            // database whose stamp row is missing (S-195 item 5). Nothing is
            // written; a new database enters through `create_current_layout`.
            None => return Err(MigrationChainError::MigrationRequired),
        };
        // The post-prepare passes (quality rank and outcome spelling backfills,
        // canonical payload convergence, template fact re-projection) read the
        // derivation and canonical value tables on this storage next: a current
        // estate, and a historical one at the end of its chain, returns with its
        // source-store declarations attached (no DDL, no write) so those reads
        // are declared here.
        let attach = |storage: &Arc<dyn persistence_kit::Storage>| {
            genius_locus_kit::hydration::attach_recorded_source_store_schemas(storage.as_ref())
                .map_err(|e| MigrationChainError::Storage(format!("source-store declarations: {e:?}")))
        };
        if found == EstateFormatVersion::CURRENT {
            attach(&storage)?;
            return Ok(MigrationChainReport::default());
        }
        if found > EstateFormatVersion::CURRENT {
            return Err(MigrationChainError::UnsupportedFuture {
                found,
                current: EstateFormatVersion::CURRENT,
            });
        }
        match compiled_floor() {
            Some(floor) if found < floor => {
                return Err(MigrationChainError::BelowCompiledFloor { found, floor });
            }
            Some(_) => {}
            None => {
                return Err(MigrationChainError::NoHistoricalMigrationsCompiled {
                    found,
                    current: EstateFormatVersion::CURRENT,
                });
            }
        }
        let report = run_compiled_chain(self, handle, now_millis, models, found)?;
        attach(&storage)?;
        Ok(report)
    }

    fn create_current_layout(
        &mut self,
        handle: &genius_locus_kit::handle::EstateHandle,
        new_database: genius_locus_kit::NewEstateDatabase,
        now_millis: i64,
    ) -> Result<MigrationChainReport, MigrationChainError> {
        let storage = self.migration_storage(handle).ok_or_else(|| {
            MigrationChainError::Storage("no storage registered for estate".to_string())
        })?;
        let format_store = EstateFormatStore::new(Arc::clone(&storage));
        // The token says the database was new when it was classified; the
        // read says it is still unstamped now, so a token cannot be spent on a
        // stamped estate. The identity check then refuses a token minted for
        // another database.
        if let Some(found) = format_store.read_if_present()? {
            return Err(MigrationChainError::NotNewDatabase { found });
        }
        if !new_database.is_for(storage.as_ref())? {
            return Err(MigrationChainError::TokenForAnotherDatabase);
        }
        // The current layout, created before the stamp advances. No geometry
        // normalization runs: a database this build creates has zero reserved
        // bytes per page (geometry_normalization's
        // `a_new_estate_needs_no_geometry_normalization` pins it), so there is
        // nothing to repair. No historical capsule applies.
        storage.open(&genius_locus_kit::hydration::composite_schema())
            .map_err(|e| MigrationChainError::Storage(format!("fresh composite schema: {e:?}")))?;
        storage.open(&genius_locus_kit::derivations::DerivationStore::schema_declaration())
            .map_err(|e| MigrationChainError::Storage(format!("fresh derivation schema: {e:?}")))?;
        storage.open(&locus_kit::fact_derivation_binding::FactDerivationBindingStore::schema_declaration())
            .map_err(|e| MigrationChainError::Storage(format!("fresh binding schema: {e:?}")))?;
        storage.open(&corpus_kit_providers::wing_lexicon_store::WingLexiconStore::payload_schema_declaration())
            .map_err(|e| MigrationChainError::Storage(format!("fresh wing lexicon schema: {e:?}")))?;
        storage.open(&locus_kit::fact_enumeration::FactCanonicalValueStore::schema_declaration())
            .map_err(|e| MigrationChainError::Storage(format!("fresh canonical facts schema: {e:?}")))?;
        storage.open(&genius_locus_kit::preferred_worker::PreferredWorkerStore::schema_declaration())
            .map_err(|e| MigrationChainError::Storage(format!("fresh worker schema: {e:?}")))?;
        format_store.stamp(EstateFormatVersion::CURRENT, now_millis)?;
        Ok(MigrationChainReport::default())
    }
}
