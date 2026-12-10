//! Errors the 1.11 → 1.12 wing PPMI schema capsule raises.

use genius_locus_kit::estate_format::EstateFormatVersion;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum WingLexiconMigrationError {
    UnsupportedFormat(Option<EstateFormatVersion>),
    Storage(String),
    IncompleteSchema,
}
