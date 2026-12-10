// The capsule dispatch behind the migration chain, in each build's two forms.
// Held whole past 150 lines: the dispatch is one function whose feature-gated
// steps share one storage handle and one report.

// The capsules' functions and extension traits are crate-root names, present
// as the feature gates below select them.
use crate::*;
use genius_locus_kit::estate_format::EstateFormatVersion;
#[cfg(feature = "migration-v1-18-to-v1-19")]
use std::sync::Arc;

/// The capsule dispatch behind `run_migration_chain`, entered only for a
/// historical stamp between the compiled floor and the current format. The
/// gate is the last capsule in the chain: a build without it cannot reach
/// the current format, whatever older capsules it compiled.
#[cfg(feature = "migration-v1-18-to-v1-19")]
pub(super) fn run_compiled_chain(
    coordinator: &mut genius_locus_kit::coordinator::EstateCoordinator,
    handle: &genius_locus_kit::handle::EstateHandle,
    now_millis: i64,
    models: Vec<corpus_kit::EmbeddingModelConfig>,
    found: EstateFormatVersion,
) -> Result<MigrationChainReport, MigrationChainError> {
    #[cfg(feature = "migration-v1-4-to-v1-5")]
    {
        // Step 1 of the 1.4 -> 1.5 capsule, ahead of the chain: move the
        // vector tier's ledger rows to their SynapseKit ids so no capsule
        // below, and no store wired after this call, opens under the old
        // id and replays the vector ladder (I-24). Idempotent; stamps
        // nothing.
        coordinator.rewrite_storage_ledger_kit_ids(handle).map_err(|error| {
            MigrationChainError::Capsule(format!("storage-ledger-kit-id rewrite: {error:?}"))
        })?;
    }
    #[cfg(feature = "migration-v1-0-to-v1-1")]
    if found < EstateFormatVersion::V1_1 {
        coordinator.run_shared_content_migration(handle, now_millis, models)
            .map_err(|error| {
                MigrationChainError::Capsule(format!("shared-content migration: {error:?}"))
            })?;
    }
    #[cfg(not(feature = "migration-v1-0-to-v1-1"))]
    let _ = models;
    // `found` is read by the ungated `found < V1_11` check below, so this
    // binding has no effect.
    #[cfg(not(feature = "migration-v1-5-to-v1-6"))]
    let _ = found;
    #[cfg(feature = "migration-v1-4-to-v1-5")]
    if found < EstateFormatVersion::V1_5 {
        // Step 2 of the 1.4 -> 1.5 capsule: the rewrite again (a no-op
        // after the call at the top of the chain) and the V1_5 stamp,
        // written only now that every older capsule has stamped its own
        // format.
        coordinator.run_storage_ledger_kit_id_migration(handle, now_millis)
            .map_err(|error| {
                MigrationChainError::Capsule(format!(
                    "storage-ledger-kit-id migration: {error:?}"
                ))
            })?;
    }
    #[cfg(feature = "migration-v1-5-to-v1-6")]
    if found < EstateFormatVersion::V1_6 {
        // The 1.5 -> 1.6 capsule: replay CorpusKit's checkpoint ladder (v4
        // drops corpus_index_state.composition_policy) and write the V1_6
        // stamp (I-25).
        coordinator.run_index_composition_column_drop_migration(handle, now_millis)
            .map_err(|error| {
                MigrationChainError::Capsule(format!(
                    "index-composition column-drop migration: {error:?}"
                ))
            })?;
    }
    // The 1.6 -> 1.7 capsule: vacuum the whole-record float rows and the
    // hnsw_graph rows, rebuild the binary sidecar, release the float
    // representation claim and write the V1_7 stamp (I-26).
    #[cfg(feature = "migration-v1-6-to-v1-7")]
    if found < EstateFormatVersion::V1_7 {
        coordinator.run_whole_record_float_vacuum_migration(handle, now_millis)
            .map_err(|error| {
                MigrationChainError::Capsule(format!(
                    "whole-record float vacuum migration: {error:?}"
                ))
            })?;
    }
    // The 1.7 -> 1.8 capsule: seed `fact_extraction = "off"` when absent and
    // write the V1_8 stamp (I-27).
    #[cfg(feature = "migration-v1-7-to-v1-8")]
    if found < EstateFormatVersion::V1_8 {
        coordinator.run_fact_extraction_setting_migration(handle, now_millis)
            .map_err(|error| {
                MigrationChainError::Capsule(format!(
                    "fact-extraction-setting migration: {error:?}"
                ))
            })?;
    }
    // The 1.8 -> 1.9 capsule: seed the five remaining preferences "on" when
    // absent, create recall_ratings and write the V1_9 stamp (I-28). `found`
    // is below CURRENT here, so the capsule always applies.
    #[cfg(feature = "migration-v1-8-to-v1-9")]
    if found < EstateFormatVersion::V1_9 { coordinator.run_preference_seed_migration(handle, now_millis)
        .map_err(|error| {
            MigrationChainError::Capsule(format!(
                "preference-seed migration: {error:?}"
            ))
        })?;
    }
    let storage = coordinator.migration_storage(handle).ok_or_else(|| MigrationChainError::Storage("no storage registered".into()))?;
    // The bool that `migrate_matrix_records` returns (true = legacy blob found)
    // is discarded here.
    #[cfg(feature = "migration-v1-9-to-v1-10")]
    if found < EstateFormatVersion::V1_10 {
        migrate_matrix_records(Arc::clone(&storage), &uuid_string(handle), now_millis, Default::default())
            .map_err(|e| MigrationChainError::Capsule(e.to_string()))?;
    }
    #[cfg(not(feature = "migration-v1-9-to-v1-10"))]
    if found < EstateFormatVersion::V1_10 {
        return Err(MigrationChainError::NoHistoricalMigrationsCompiled { found, current: EstateFormatVersion::CURRENT });
    }
    if found < EstateFormatVersion::V1_11 {
        #[cfg(feature = "migration-v1-10-to-v1-11")]
        migrate_fact_derivations(Arc::clone(&storage), now_millis)
            .map_err(|e| MigrationChainError::Capsule(format!("fact derivation schema: {e:?}")))?;
        #[cfg(not(feature = "migration-v1-10-to-v1-11"))]
        return Err(MigrationChainError::NoHistoricalMigrationsCompiled { found, current: EstateFormatVersion::CURRENT });
    }
    #[cfg(feature = "migration-v1-11-to-v1-12")]
    if found < EstateFormatVersion::V1_12 {
        migrate_wing_lexicon(Arc::clone(&storage), now_millis)
            .map_err(|e| MigrationChainError::Capsule(format!("wing lexicon schema: {e:?}")))?;
    }
    #[cfg(not(feature = "migration-v1-11-to-v1-12"))]
    if found < EstateFormatVersion::V1_12 {
        return Err(MigrationChainError::NoHistoricalMigrationsCompiled { found, current: EstateFormatVersion::CURRENT });
    }
    #[cfg(feature = "migration-v1-12-to-v1-13")]
    if found < EstateFormatVersion::V1_13 {
        migrate_fact_canonical_values(Arc::clone(&storage), now_millis)
            .map_err(|e| MigrationChainError::Capsule(format!("canonical fact values: {e:?}")))?;
    }
    #[cfg(not(feature = "migration-v1-12-to-v1-13"))]
    if found < EstateFormatVersion::V1_13 {
        return Err(MigrationChainError::NoHistoricalMigrationsCompiled { found, current: EstateFormatVersion::CURRENT });
    }
    #[cfg(feature = "migration-v1-13-to-v1-14")]
    if found < EstateFormatVersion::V1_14 {
        migrate_derivation_coordination(Arc::clone(&storage), now_millis)
            .map_err(|e| MigrationChainError::Capsule(format!("derivation coordination: {e:?}")))?;
    }
    #[cfg(not(feature = "migration-v1-13-to-v1-14"))]
    if found < EstateFormatVersion::V1_14 {
        return Err(MigrationChainError::NoHistoricalMigrationsCompiled { found, current: EstateFormatVersion::CURRENT });
    }
    // The 1.14 → 1.15 template-mask capsule (ADR-037) applies LocusKit v22,
    // re-stamps the composite and stamps 1.15.
    #[cfg(feature = "migration-v1-14-to-v1-15")]
    if found < EstateFormatVersion::V1_15 {
        migrate_template_mask(Arc::clone(&storage), now_millis)
            .map_err(|e| MigrationChainError::Capsule(format!("template mask: {e:?}")))?;
    }
    #[cfg(not(feature = "migration-v1-14-to-v1-15"))]
    if found < EstateFormatVersion::V1_15 {
        return Err(MigrationChainError::NoHistoricalMigrationsCompiled { found, current: EstateFormatVersion::CURRENT });
    }
    // The 1.15 → 1.16 derivation quality rank capsule applies
    // GeniusLocusKitDerivations v2, re-stamps the composite and stamps 1.16.
    #[cfg(feature = "migration-v1-15-to-v1-16")]
    if found < EstateFormatVersion::V1_16 {
        migrate_derivation_quality_rank(Arc::clone(&storage), now_millis)
            .map_err(|e| MigrationChainError::Capsule(format!("derivation quality rank: {e:?}")))?;
    }
    #[cfg(not(feature = "migration-v1-15-to-v1-16"))]
    if found < EstateFormatVersion::V1_16 {
        return Err(MigrationChainError::NoHistoricalMigrationsCompiled { found, current: EstateFormatVersion::CURRENT });
    }
    // The 1.16 → 1.17 grant wire-form hop rewrites every legacy grants
    // scope_json / lifetime_json to the type-tagged form and stamps 1.17.
    let mut report = MigrationChainReport::default();
    #[cfg(feature = "migration-v1-16-to-v1-17")]
    if found < EstateFormatVersion::V1_17 {
        report.grant_unreadable_ids = migrate_grant_wire_form(Arc::clone(&storage), now_millis)
            .map_err(|e| MigrationChainError::Capsule(format!("grant wire form: {e:?}")))?
            .unreadable_ids;
    }
    #[cfg(not(feature = "migration-v1-16-to-v1-17"))]
    if found < EstateFormatVersion::V1_17 {
        return Err(MigrationChainError::NoHistoricalMigrationsCompiled { found, current: EstateFormatVersion::CURRENT });
    }
    // The 1.17 → 1.18 tombstone shared-rows hop: every CorpusKit tombstone
    // without bit 16 gains it, so CorpusKit's release sweep deletes the
    // shared-family rows it kept, and it stamps 1.18. It runs only for a stamp
    // below 1.18: a 1.18 estate has nothing for it to do and goes straight to
    // the stamp hop below.
    #[cfg(feature = "migration-v1-17-to-v1-18")]
    if found < EstateFormatVersion::V1_18 {
        migrate_tombstone_shared_rows(Arc::clone(&storage), now_millis)
            .map_err(|e| MigrationChainError::Capsule(format!("tombstone shared rows: {e:?}")))?;
    }
    #[cfg(not(feature = "migration-v1-17-to-v1-18"))]
    if found < EstateFormatVersion::V1_18 {
        return Err(MigrationChainError::NoHistoricalMigrationsCompiled { found, current: EstateFormatVersion::CURRENT });
    }
    // The 1.18 → 1.19 posture-declaration stamp hop is the last write of the
    // chain: it stamps 1.19 and writes no data. The chain only reaches it with a
    // stamp of 1.18 or lower, and the hops above have raised every lower stamp to 1.18.
    migrate_posture_declaration_stamp(storage, now_millis)
        .map_err(|e| MigrationChainError::Capsule(format!("posture declaration stamp: {e:?}")))?;
    Ok(report)
}

#[cfg(feature = "migration-v1-9-to-v1-10")]
fn uuid_string(handle: &genius_locus_kit::handle::EstateHandle) -> String {
    let b = handle.estate_uuid;
    format!("{:02x}{:02x}{:02x}{:02x}-{:02x}{:02x}-{:02x}{:02x}-{:02x}{:02x}-{:02x}{:02x}{:02x}{:02x}{:02x}{:02x}",
        b[0],b[1],b[2],b[3],b[4],b[5],b[6],b[7],b[8],b[9],b[10],b[11],b[12],b[13],b[14],b[15])
}

/// No compiled chain reaches the current format, so a historical estate
/// cannot be served by this build. The estate is refused with
/// `NoHistoricalMigrationsCompiled`.
#[cfg(not(feature = "migration-v1-18-to-v1-19"))]
pub(super) fn run_compiled_chain(
    _coordinator: &mut genius_locus_kit::coordinator::EstateCoordinator,
    _handle: &genius_locus_kit::handle::EstateHandle,
    _now_millis: i64,
    _models: Vec<corpus_kit::EmbeddingModelConfig>,
    found: EstateFormatVersion,
) -> Result<MigrationChainReport, MigrationChainError> {
    Err(MigrationChainError::NoHistoricalMigrationsCompiled {
        found,
        current: EstateFormatVersion::CURRENT,
    })
}
