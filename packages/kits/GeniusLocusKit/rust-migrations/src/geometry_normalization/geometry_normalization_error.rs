// Geometry normalization's error, its Display text and its conversions.

use persistence_kit::StorageError;

/// Error variants for geometry normalization failures.
#[derive(Debug)]
pub enum GeometryNormalizationError {
    /// A file I/O operation failed.
    Io(std::io::Error),
    /// A SQLite-layer operation failed.
    Sqlite(rusqlite::Error),
    /// Replaying a stored schema object, reconciling its columns, or copying
    /// its rows failed; carries the object's `sqlite_schema` type and name.
    SchemaReplay {
        /// The object's `sqlite_schema` type.
        kind: String,
        /// The object's `sqlite_schema` name.
        name: String,
        /// The SQLite error from the failed operation.
        error: rusqlite::Error,
    },
    /// The SQLite open entry point refused because the process's SQLite
    /// initialisation failed; carries PersistenceKit's `StorageError` refusal
    /// from `sqlite_open_v2` unchanged.
    SqliteInitialize(StorageError),
    /// The sibling file had unexpected nonzero reserve after export.
    SiblingReserveNonZero(i32),
}

impl std::fmt::Display for GeometryNormalizationError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Io(e) => write!(f, "geometry normalization I/O error: {e}"),
            Self::Sqlite(e) => write!(f, "geometry normalization SQLite error: {e}"),
            Self::SchemaReplay { kind, name, error } => write!(
                f,
                "geometry normalization SQLite error replaying {kind} \"{name}\": {error}"
            ),
            Self::SqliteInitialize(e) => write!(f, "{e}"),
            Self::SiblingReserveNonZero(v) => {
                write!(
                    f,
                    "geometry normalization: sibling reserve={v} after export (expected 0)"
                )
            }
        }
    }
}

impl std::error::Error for GeometryNormalizationError {}

impl From<StorageError> for GeometryNormalizationError {
    fn from(e: StorageError) -> Self {
        Self::SqliteInitialize(e)
    }
}

impl From<rusqlite::Error> for GeometryNormalizationError {
    fn from(e: rusqlite::Error) -> Self {
        Self::Sqlite(e)
    }
}

impl From<std::io::Error> for GeometryNormalizationError {
    fn from(e: std::io::Error) -> Self {
        Self::Io(e)
    }
}
