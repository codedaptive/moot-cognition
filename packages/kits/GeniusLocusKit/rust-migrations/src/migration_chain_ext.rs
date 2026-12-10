// The migration chain's entry points on the coordinator.

use crate::{MigrationChainError, MigrationChainReport};

/// The compiled historical chain, run in format order from the persisted
/// estate format:
///
/// 1. Read the stamp. An unstamped estate is refused (`MigrationRequired`)
///    and nothing is written: the chain never infers that a database is new
///    (S-195, S-213). A new database takes the current layout through
///    `create_current_layout`, with the `NewEstateDatabase` token the
///    classifier minted before the store opened. A current estate returns at
///    once. A stamp above `CURRENT` is refused (`UnsupportedFuture`); a
///    stamp below `compiled_floor()` is refused (`BelowCompiledFloor`); a
///    historical stamp in a build whose chain does not reach the current
///    format is refused (`NoHistoricalMigrationsCompiled`). A refusal
///    writes nothing.
/// 2. Dispatch from the detected version: the 1.4 -> 1.5 ledger rewrite
///    first (the 1.0 -> 1.1 capsule opens the vector store, whose ladder
///    must find its row under the new id), then 1.0 -> 1.1 (shared content,
///    which stamps 1.1) for a stamp below 1.1, then the 1.4 -> 1.5 stamp
///    (storage ledger kit ids) for a stamp below 1.5, then 1.5 -> 1.6 (the
///    composition_policy column drop, which stamps 1.6) for a stamp below
///    1.6, then 1.6 -> 1.7 (the whole-record float vacuum, which stamps 1.7)
///    for a stamp below 1.7, then 1.7 -> 1.8 (the fact-extraction-setting
///    seed, which stamps 1.8), then each later capsule in format order. The
///    last is the 1.18 -> 1.19 posture-declaration stamp hop, which writes the
///    final stamp and no data. No capsule separates the 1.1, 1.2,
///    1.3 and 1.4 stamps. CorpusKit's own ladder adds the 1.1 -> 1.2 column at
///    open, schema v19 removes the 1.2 -> 1.3 column, and the 1.3 -> 1.4
///    setting is retired along with the index composition policy.
///    The 1.4 -> 1.5 capsule runs directly on any of them.
///
/// Every capsule is idempotent, so a chain interrupted after a capsule's
/// stamp resumes from that stamp on the next call.
pub trait MigrationChainExt {
    /// Run the compiled capsules the persisted format calls for. `models`
    /// is the embedding ensemble the shared-content capsule rebuilds the
    /// derived lanes with; it is unused when that capsule is not compiled
    /// or not needed. The `Ok` report names what the chain could not carry
    /// forward (`MigrationChainReport`).
    fn run_migration_chain(
        &mut self,
        handle: &genius_locus_kit::handle::EstateHandle,
        now_millis: i64,
        models: Vec<corpus_kit::EmbeddingModelConfig>,
    ) -> Result<MigrationChainReport, MigrationChainError>;
    fn run_offline_migration_chain(
        &mut self,
        handle: &genius_locus_kit::handle::EstateHandle,
        now_millis: i64,
        models: Vec<corpus_kit::EmbeddingModelConfig>,
    ) -> Result<MigrationChainReport, MigrationChainError>;
    /// Give a NEW database the current layout and stamp it `CURRENT`
    /// (S-195's creation stamp). `new_database` is the classifier's proof,
    /// taken before the store opened (`estate_database_classifier::classify`
    /// on a PostgreSQL or InMemory storage, `sqlite_file` on a SQLite path).
    /// Before any write, in order: the stamp is read again
    /// and a stamped database is refused (`NotNewDatabase`); then a token
    /// whose identity is not the estate's migration storage's
    /// (`NewEstateDatabase::is_for`) is refused (`TokenForAnotherDatabase`);
    /// an identity that cannot be computed is `Storage`. Each refusal writes
    /// nothing. Otherwise the six current-layout schemas are opened and the
    /// stamp is written last. No capsule runs and no migration completion is
    /// recorded.
    fn create_current_layout(
        &mut self,
        handle: &genius_locus_kit::handle::EstateHandle,
        new_database: genius_locus_kit::NewEstateDatabase,
        now_millis: i64,
    ) -> Result<MigrationChainReport, MigrationChainError>;
}
