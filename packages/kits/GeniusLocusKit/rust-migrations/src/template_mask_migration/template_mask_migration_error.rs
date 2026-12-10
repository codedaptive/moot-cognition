//! Errors the 1.14 → 1.15 template-mask capsule raises.

use genius_locus_kit::estate_format::EstateFormatVersion;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TemplateMaskMigrationError {
    UnsupportedFormat(Option<EstateFormatVersion>),
    Storage(String),
}
