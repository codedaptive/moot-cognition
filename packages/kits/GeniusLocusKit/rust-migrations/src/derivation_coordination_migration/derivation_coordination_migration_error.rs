//! Errors the 1.13 → 1.14 derivation coordination capsule raises.

use genius_locus_kit::estate_format::EstateFormatVersion;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum DerivationCoordinationMigrationError {
    UnsupportedFormat(Option<EstateFormatVersion>),
    InconsistentBinding(String),
    Storage(String),
}
