// hydration.rs — GLK-level hydrate-on-launch integration.
//
// Wires `persistence_kit::replication::hydrate` into the EstateCoordinator
// startup sequence so an in-memory estate can be rebuilt from a durable
// (SQLite) backend on launch.
//
// HYDRATE SEQUENCE:
//
//   1. Schema open    — open both in_memory and durable with the composite
//                       GLK schema (`composite_schema()`, the live sum of the
//                       twelve component schema versions).
//                       This advances both storages to the composite version so
//                       the replication schema gate (global version check) passes.
//   2. Row and audit snapshot — replication::hydrate copies all schema-declared
//                       tables (including tombstones and append-only rows)
//                       verbatim from durable into in_memory, and copies
//                       _storagekit_audit events via the AuditLog protocol path.
//   3. Estate open    — InMemoryDrawerStore::with_storage opens the LocusKit
//                       schema on the already-populated in_memory storage (the
//                       open() call is a no-op because the LocusKit per-kit
//                       schema version is below the already-applied composite
//                       version). Estate::open reads the manifest that was
//                       copied in phase 2.
//   4. Audit-log feed — two feeds into one stored UnifiedAuditLog:
//                       (a) walk all drawers in the estate; for each drawer call
//                       estate.audit_trail(id) and bridge each
//                       substrate_types::AuditEvent → [UnifiedAuditEntry].
//                       (b) synthetic pass: read `_storagekit_audit` directly
//                       for the six grant-lifecycle / sensitivity-unlock
//                       synthetic verbs. Five of the six are keyed on a
//                       synthetic id (a grant or denial id, not a drawer id), so
//                       the per-drawer walk in (a) cannot reach them — pass (b)
//                       recovers them. Idempotent union with (a) via the G-Set.
//   5. Matrix rebuild — MatrixTier::full_rebuild(log, event_times) always runs
//                       from the log. It does not load a persisted generation.
//                       It runs both passes:
//                         Pass 1 (rebuild)          → F, O, C, live_row_count
//                         Pass 2 (rebuild_temporal) → T, temporal_watermark_hlc
//                       Both MUST run for temporal state to be populated.
//   Registration      — EstateCoordinator::open_hydrating installs the estate,
//                       the unified log and the tier (register_matrix_tier).
//
// WHY rows-then-Estate-open ordering: Estate::open reads the manifest from
// storage to derive the estate UUID and zoom window. If open runs before
// the row-snapshot is present, the manifest is absent and open fails.
//
// Schema gate note: the Rust replication::replicate_full checks the GLOBAL
// current_schema_version() on both backends (not per-kit). The composite
// GLK schema is opened on BOTH sides so MAX(versions) matches on
// both, satisfying the gate. Because the composite version is the SUM of the
// component versions it is always >= every component's per-kit version, so
// opening the composite always advances the global counter to the composite version.
//
// Surface and schema gate: GENIUSLOCUSKIT_INTERFACE,
// "Swift/Rust Concordance: hydrate-on-launch".

// ─────────────────────────────────────────────────────────────────
// DO NOT REIMPLEMENT SUBSTRATE MATH.
//
// The substrate publishes conformance-gated, byte-identical
// implementations of every primitive listed in
// docs/engineering/HARNESS_REFERENCE.md. If you
// need a SimHash, Hamming distance, OR-reduce, Fingerprint256 op,
// HammingNN top-K, HLC tick, AuditGate admit, MatrixDecay, audit-
// log fold, Bradley-Terry update, NMF, FFT, eigenvalue centrality,
// or any other substrate primitive, it's already in substrate-types,
// substrate-kernel, or substrate-ml.
// Specs: SUBSTRATETYPES_SPEC, SUBSTRATEKERNEL_SPEC and SUBSTRATEML_SPEC.
// Drift is caught by `make harness-validate-vectors`.
// ─────────────────────────────────────────────────────────────────

pub(crate) use crate::audit::write_synthetic_audit_event::write_synthetic_audit_event;

mod attach_recorded_source_store_schemas;
mod bridge_audit_event;
mod bridge_storage_audit_event;
mod composite_schema;
mod derivation_hops_after_v1;
mod derivations_v1_schema;
mod estate_coordinator_open_estate_directly;
mod estate_coordinator_open_hydrating;
mod feed_audit_log_from_estate;
mod feed_synthetic_audit_entries;
mod flush;
mod frozen_composite_schema;
mod historical_migration_schema;
mod hydrate_error;
mod hydrated_estate;
mod is_synthetic_verb;
mod open_hydrating;
mod pre_p03_composite_schema;
mod pre_p06_composite_schema;
mod pre_p11_composite_schema;
mod pre_p14_composite_schema;
mod pre_quality_rank_composite_schema;
mod pre_template_mask_composite_schema;
mod source_store_schemas;
mod synthetic_audit_value_codec;
mod synthetic_entry_from_substrate_event;
mod verb_from_str;

#[cfg(test)]
mod composite_version_tests;
#[cfg(test)]
mod audit_bridge_anchor_tests;

pub use attach_recorded_source_store_schemas::attach_recorded_source_store_schemas;
pub use bridge_audit_event::bridge_audit_event;
pub use composite_schema::composite_schema;
pub use derivations_v1_schema::derivations_v1_schema;
pub use flush::flush;
pub use historical_migration_schema::historical_migration_schema;
pub use hydrate_error::HydrateError;
pub use hydrated_estate::HydratedEstate;
pub use open_hydrating::open_hydrating;
pub use pre_p03_composite_schema::pre_p03_composite_schema;
pub use pre_p06_composite_schema::pre_p06_composite_schema;
pub use pre_p11_composite_schema::pre_p11_composite_schema;
pub use pre_p14_composite_schema::pre_p14_composite_schema;
pub use pre_quality_rank_composite_schema::pre_quality_rank_composite_schema;
pub use pre_template_mask_composite_schema::pre_template_mask_composite_schema;
pub use source_store_schemas::source_store_schemas;
pub(crate) use bridge_storage_audit_event::bridge_storage_audit_event;
pub(crate) use feed_audit_log_from_estate::feed_audit_log_from_estate;
pub(crate) use feed_synthetic_audit_entries::feed_synthetic_audit_entries;
pub(crate) use frozen_composite_schema::frozen_composite_schema;
pub(crate) use is_synthetic_verb::is_synthetic_verb;
pub(crate) use synthetic_audit_value_codec::SyntheticAuditValueCodec;
