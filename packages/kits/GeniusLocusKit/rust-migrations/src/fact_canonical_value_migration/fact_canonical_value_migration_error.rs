//! Errors the 1.12 → 1.13 canonical-fact schema capsule raises.

use genius_locus_kit::estate_format::EstateFormatVersion;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum FactCanonicalValueMigrationError {
    UnsupportedFormat(Option<EstateFormatVersion>),
    Storage(String),
    IncompleteSchema,
}
