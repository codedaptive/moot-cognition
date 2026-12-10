// estate_database_state.rs: S-195's states of a database.

use crate::estate_format::EstateFormatVersion;

use super::NewEstateDatabase;

/// S-195's states of a database, read before any store opens on it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum EstateDatabaseState {
    /// A PostgreSQL or InMemory storage with no tables (`classify`), or an
    /// absent or zero-length SQLite file (`sqlite_file`).
    New(NewEstateDatabase),
    /// No PersistenceKit ledger where one is required: a PostgreSQL or
    /// InMemory storage with tables, or a SQLite storage (any file a storage
    /// was built on). It is refused, never created over (S-234 R-1).
    NotAnEstate,
    /// The ledger exists and the `glk_estate_format` row does not: an
    /// initialized database whose stamp is missing. Refused, never stamped;
    /// `mootx01 upgrade` recovers it.
    MigrationRequired,
    /// Any stamp. The caller compares it with `EstateFormatVersion::CURRENT`.
    Stamped(EstateFormatVersion),
}
