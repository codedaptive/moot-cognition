// Why the migration chain refused or failed, with its Display text and conversions.

use genius_locus_kit::estate_format::{EstateFormatError, EstateFormatVersion};

/// Why `run_migration_chain` refused or failed. `Capsule` and `Storage` carry
/// the capsule's own error text.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum MigrationChainError {
    /// The persisted estate format is older than the oldest capsule this
    /// build compiled; no chain reaches it.
    BelowCompiledFloor {
        found: EstateFormatVersion,
        floor: EstateFormatVersion,
    },
    /// The persisted estate format is newer than this runtime; a newer
    /// build owns that layout.
    UnsupportedFuture {
        found: EstateFormatVersion,
        current: EstateFormatVersion,
    },
    /// The estate is historical and this build compiled no chain that
    /// reaches the current format.
    NoHistoricalMigrationsCompiled {
        found: EstateFormatVersion,
        current: EstateFormatVersion,
    },
    /// The estate-format read or stamp failed.
    Storage(String),
    OfflineUpgradeRequired,
    /// A compiled capsule failed; the text names the capsule and its error.
    Capsule(String),
    /// The estate has no format stamp and the caller passed no proof that
    /// its database was new (S-195, S-213): an initialized database whose
    /// stamp row is missing. Refused with nothing written; `mootx01 upgrade`
    /// recovers it. A new database goes through `create_current_layout`.
    MigrationRequired,
    /// `create_current_layout` found a stamp: the token was taken before
    /// another writer stamped the database, or for another database that is
    /// stamped (the stamp is read before the token's identity). Refused with
    /// nothing written.
    NotNewDatabase { found: EstateFormatVersion },
    /// `create_current_layout` found no stamp, and the token was minted for
    /// another database than the estate's migration storage
    /// (`NewEstateDatabase::is_for`). Refused with nothing written.
    TokenForAnotherDatabase,
}

impl std::fmt::Display for MigrationChainError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::BelowCompiledFloor { found, floor } => write!(
                f,
                "estate format {found} is below this build's compiled migration floor {floor}"
            ),
            Self::UnsupportedFuture { found, current } => {
                write!(f, "estate format {found} is newer than this GLK {current} runtime")
            }
            Self::NoHistoricalMigrationsCompiled { found, current } => write!(
                f,
                "this GLK {current} build contains no historical migration capsules for estate format {found}"
            ),
            Self::OfflineUpgradeRequired => write!(f, "matrix storage upgrade required; run mootx01 upgrade with the estate stopped"),
            Self::Storage(reason) => write!(f, "estate-format store: {reason}"),
            Self::Capsule(reason) => write!(f, "{reason}"),
            Self::MigrationRequired => write!(
                f,
                "estate is initialized but carries no format stamp; run mootx01 upgrade with the estate stopped"
            ),
            Self::NotNewDatabase { found } => write!(
                f,
                "estate format {found} is already stamped; only a new database takes the current layout"
            ),
            Self::TokenForAnotherDatabase => {
                write!(f, "the new-database token was minted for another database")
            }
        }
    }
}

impl std::error::Error for MigrationChainError {}

impl From<EstateFormatError> for MigrationChainError {
    fn from(error: EstateFormatError) -> Self {
        Self::Storage(format!("{error:?}"))
    }
}
