// Why the grant wire-form hop refused or failed.

use genius_locus_kit::estate_format::EstateFormatVersion;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum GrantWireFormMigrationError {
    UnsupportedFormat(Option<EstateFormatVersion>),
    Storage(String),
}
