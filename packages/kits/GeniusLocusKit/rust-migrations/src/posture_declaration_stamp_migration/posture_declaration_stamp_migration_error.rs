//! Errors the 1.18 → 1.19 posture-declaration stamp hop raises.

use genius_locus_kit::estate_format::EstateFormatVersion;

/// Errors the 1.18→1.19 posture-declaration stamp hop raises.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum PostureDeclarationStampMigrationError {
    /// The estate carries a stamp other than 1.18 or 1.19, or no stamp. The hop
    /// refuses before any write, so the estate is left unchanged.
    UnsupportedFormat(Option<EstateFormatVersion>),
    /// Reading or writing the format stamp fails with the storage error's details.
    Storage(String),
}
