//! Optional historical migration catalog for GeniusLocusKit.
//!
//! The default feature set is empty. Consumers select the oldest supported
//! estate-format floor; additive features compile only the contiguous capsules
//! from that floor to the current runtime.
//!
//! Geometry normalization is unconditional. It is a file-geometry concern, not
//! a schema concern, and runs on any plaintext estate with nonzero
//! reserved-bytes-per-page regardless of migration floor.
//!
//! Layout adoptions: none. Every estate lives under
//! `<data directory>/databases/<name>/`, so there is no flat layout for a layout
//! capsule to move.
//!
//! Base-directory capsule: one. The layout inside the base does not move.
//! On Windows the base itself moves, from `%LOCALAPPDATA%\MOOTx01`
//! to `%LOCALAPPDATA%\com.mootx01.ce`. `windows_base_directory_adoption` moves
//! the old base's content into the new one before the catalog opens.

// Over 150 lines: a crate root's module declarations and re-exports cannot leave it.

/// The integration tests' scratch-directory guard, shared with the unit tests.
#[cfg(test)]
#[path = "../tests/scratch/mod.rs"]
mod test_scratch;

// Geometry normalization: unconditional and format-agnostic, not gated on any
// migration trait. The SQLCipher attachFunc heuristic bug affects any plaintext
// estate created by Apple's SEE-provisioned sqlite3, whatever its schema version.
mod estate_manifest_refresh;
pub use estate_manifest_refresh::*;

// Windows base-directory adoption: unconditional, for the same reason
// geometry normalization is. The old base can hold an estate of any format,
// so gating it on a migration floor would strand the machines furthest
// behind. It runs before the catalog opens, not inside the chain.
mod windows_base_directory_adoption;
pub use windows_base_directory_adoption::*;

mod geometry_normalization;
pub use geometry_normalization::*;

#[cfg(feature = "migration-v1-0-to-v1-1")]
mod shared_content_migration;

#[cfg(feature = "migration-v1-0-to-v1-1")]
pub use shared_content_migration::*;

// GLK 1.4 → 1.5 capsule: moves the vector tier's schema-version ledger rows
// from their former ids to their current SynapseKit ids on populated estates.
#[cfg(feature = "migration-v1-4-to-v1-5")]
mod storage_ledger_kit_id_migration;

#[cfg(feature = "migration-v1-4-to-v1-5")]
pub use storage_ledger_kit_id_migration::*;

// GLK 1.5 → 1.6 capsule: drops corpus_index_state.composition_policy from
// populated estates by replaying CorpusKit's checkpoint ladder.
#[cfg(feature = "migration-v1-5-to-v1-6")]
mod index_composition_column_drop_migration;

#[cfg(feature = "migration-v1-5-to-v1-6")]
pub use index_composition_column_drop_migration::*;

// GLK 1.6 → 1.7 capsule: vacuums the whole-record float rows and the
// hnsw_graph rows from populated estates, rebuilds the binary sidecar and
// releases the float representation claim.
#[cfg(feature = "migration-v1-6-to-v1-7")]
mod whole_record_float_vacuum_migration;

#[cfg(feature = "migration-v1-6-to-v1-7")]
pub use whole_record_float_vacuum_migration::*;

// GLK 1.7 → 1.8 capsule: seeds `fact_extraction = "off"` on populated
// estates that carry no value for the key, making the off-by-default contract
// explicit.
#[cfg(feature = "migration-v1-7-to-v1-8")]
mod fact_extraction_setting_migration;

#[cfg(feature = "migration-v1-7-to-v1-8")]
pub use fact_extraction_setting_migration::*;

// GLK 1.8 → 1.9 capsule: seeds the five remaining preferences `"on"` on
// populated estates that carry no value for the key and creates the
// `recall_ratings` table.
#[cfg(feature = "migration-v1-8-to-v1-9")]
mod preference_seed_migration;

#[cfg(feature = "migration-v1-8-to-v1-9")]
pub use preference_seed_migration::*;

#[cfg(feature = "migration-v1-9-to-v1-10")]
mod matrix_record_migration;
#[cfg(feature = "migration-v1-9-to-v1-10")]
pub use matrix_record_migration::*;

#[cfg(feature = "migration-v1-10-to-v1-11")]
mod fact_derivation_migration;
#[cfg(feature = "migration-v1-11-to-v1-12")]
mod wing_lexicon_migration;
#[cfg(feature = "migration-v1-11-to-v1-12")]
pub use wing_lexicon_migration::*;
#[cfg(feature = "migration-v1-13-to-v1-14")]
mod derivation_coordination_migration;
#[cfg(feature = "migration-v1-13-to-v1-14")]
pub use derivation_coordination_migration::{migrate_derivation_coordination, DerivationCoordinationMigrationError};
#[cfg(feature = "migration-v1-14-to-v1-15")]
mod template_mask_migration;
#[cfg(feature = "migration-v1-14-to-v1-15")]
pub use template_mask_migration::{migrate_template_mask, TemplateMaskMigrationError};
#[cfg(feature = "migration-v1-15-to-v1-16")]
mod derivation_quality_rank_migration;
#[cfg(feature = "migration-v1-15-to-v1-16")]
pub use derivation_quality_rank_migration::{migrate_derivation_quality_rank, DerivationQualityRankMigrationError};
// GLK 1.16 → 1.17 capsule: the grant wire-form hop.
#[cfg(feature = "migration-v1-16-to-v1-17")]
mod grant_wire_form_migration;
#[cfg(feature = "migration-v1-16-to-v1-17")]
pub use grant_wire_form_migration::{converted_lifetime, converted_scope, migrate_grant_wire_form,
    GrantWireFormMigrationError, GrantWireFormMigrationReport};
// GLK 1.17 → 1.18 capsule: the tombstone shared-rows hop.
#[cfg(feature = "migration-v1-17-to-v1-18")]
mod tombstone_shared_rows_migration;
#[cfg(feature = "migration-v1-17-to-v1-18")]
pub use tombstone_shared_rows_migration::{migrate_tombstone_shared_rows, TombstoneSharedRowsMigrationError,
    TombstoneSharedRowsMigrationReport};
// GLK 1.18 → 1.19 capsule: the posture-declaration stamp hop (stamp only).
#[cfg(feature = "migration-v1-18-to-v1-19")]
mod posture_declaration_stamp_migration;
#[cfg(feature = "migration-v1-18-to-v1-19")]
pub use posture_declaration_stamp_migration::{migrate_posture_declaration_stamp,
    PostureDeclarationStampMigrationError, PostureDeclarationStampMigrationReport};

// Per-result quality rank backfill: not a format capsule, so no feature gate.
// `mootx01 upgrade` runs it after the vector reclaim.
pub mod derivation_quality_rank_backfill;
pub use derivation_quality_rank_backfill::{backfill_derivation_quality_ranks, DerivationQualityRankBackfillError,
    DerivationQualityRankBackfillReport};

// Derivation outcome spelling: not a format capsule, so no feature gate.
// `mootx01 upgrade` runs it after the rank backfill.
pub mod derivation_outcome_spelling;
pub use derivation_outcome_spelling::{normalize_derivation_outcome_spellings, stored_outcome_spelling,
    DerivationOutcomeSpellingError, DerivationOutcomeSpellingReport, DERIVATION_OUTCOME_REWRITES};

// Template-fact re-projection (CONTRACT C15): not a format capsule, so no
// feature gate; `mootx01 upgrade` runs it against the installed library.
pub mod template_fact_reprojection;
pub use template_fact_reprojection::{reproject_template_facts, TemplateFactReprojectionError, TemplateFactReprojectionReport};

// Canonical payload format convergence: not a format capsule, so no feature
// gate. `mootx01 upgrade` runs it before re-projection, with only the model
// package install between them.
pub mod canonical_payload_convergence;
pub use canonical_payload_convergence::{converge_canonical_payloads, CanonicalPayloadConvergenceError, CanonicalPayloadConvergenceReport};

// Typed fact identity re-derivation: not a format capsule, so no feature gate.
// `mootx01 upgrade` runs it in the derivation quality rank step.
pub mod typed_fact_identity_rederive;
mod has_current_result;
mod source_drawer;
pub use typed_fact_identity_rederive::{rederive_retired_typed_fact_results, retired_typed_target_policy_revision,
    TypedFactRederiveError, TypedFactRederiveReport};

// Recall time convergence: not a format capsule, so no feature gate;
// `mootx01 upgrade` runs it on every invocation after the shared-content reclaim.
pub mod recall_time_convergence;
pub use recall_time_convergence::{converge_recall_trace_times, RecallTimeConvergenceError, RecallTimeConvergenceReport};

#[cfg(feature = "migration-v1-12-to-v1-13")]
mod fact_canonical_value_migration;
#[cfg(feature = "migration-v1-12-to-v1-13")]
pub use fact_canonical_value_migration::*;
#[cfg(feature = "migration-v1-10-to-v1-11")]
pub use fact_derivation_migration::*;

mod compiled_floor;
mod migration_chain_error;
mod migration_chain_ext;
mod migration_chain_ext_for_coordinator;
mod migration_chain_report;
mod run_compiled_chain;

pub use compiled_floor::compiled_floor;
pub use migration_chain_error::MigrationChainError;
pub use migration_chain_ext::MigrationChainExt;
pub use migration_chain_report::MigrationChainReport;
