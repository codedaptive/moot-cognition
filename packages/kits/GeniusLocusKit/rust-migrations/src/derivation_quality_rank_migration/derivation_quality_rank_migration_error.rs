//! Errors the 1.15 → 1.16 quality-rank schema capsule raises.

use genius_locus_kit::estate_format::EstateFormatVersion;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum DerivationQualityRankMigrationError {
    UnsupportedFormat(Option<EstateFormatVersion>),
    Storage(String),
}
