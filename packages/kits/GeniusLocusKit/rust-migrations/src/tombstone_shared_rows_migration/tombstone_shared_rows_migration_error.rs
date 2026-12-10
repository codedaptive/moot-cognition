//! Errors the 1.17 → 1.18 tombstone shared-rows hop raises.

use genius_locus_kit::estate_format::EstateFormatVersion;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TombstoneSharedRowsMigrationError {
    UnsupportedFormat(Option<EstateFormatVersion>),
    Storage(String),
}
