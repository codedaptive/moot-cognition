//! GLK estate-format 1.5 → 1.6 migration capsule.
//!
//! `corpus_index_state.composition_policy` (CorpusKit checkpoint schema v3)
//! holds a policy id that chooses nothing: every id composes the same
//! document. Populated estates still carry the column. CorpusKit drops it at
//! checkpoint v4, but a populated estate opens CorpusKit only through the
//! composite estate declarations, which carry no migrations, so the checkpoint
//! ladder never runs at serve open. This capsule replays the ladder on the
//! estate storage through
//! `Storage::migrate(&CorpusIndexStateStore::schema_declaration())` and stamps
//! the estate format V1_6 (GENIUSLOCUSKIT_SPEC I-25).
//!
//! Why the replay is safe on every estate shape:
//!   - An estate whose ledger records `CorpusKitIndexState` at v3 (a 1.0
//!     estate the shared-content capsule walked) replays v3 → v4, which drops
//!     the column.
//!   - An estate with no `CorpusKitIndexState` row is treated as fresh. The
//!     tables are created at the v4 layout with IF NOT EXISTS, an existing
//!     table is left as it is, and the ladder replays from version 0.
//!     AddColumn skips columns already present, and the v3 → v4 drop removes
//!     the column.
//!   - A second run finds the column gone. DropColumn is idempotent, so the
//!     run is a no-op.
//!
//! Placement in the chain: after the 1.4 → 1.5 stamp and before the 1.6 → 1.7
//! capsule. The 1.4 → 1.5 capsule stamps V1_5 first, so a crash mid-chain
//! never leaves an estate stamped V1_6 with an older capsule's work undone.
//! `run_migration_chain` calls this capsule after the 1.4 → 1.5 stamp.
//! `wire_substores` opens the composite declaration over the migrated table
//! afterwards.

mod index_composition_column_drop_migration_error;
mod index_composition_column_drop_migration_ext;
mod index_composition_column_drop_migration_report;

pub use index_composition_column_drop_migration_error::IndexCompositionColumnDropMigrationError;
pub use index_composition_column_drop_migration_ext::IndexCompositionColumnDropMigrationExt;
pub use index_composition_column_drop_migration_report::IndexCompositionColumnDropMigrationReport;
