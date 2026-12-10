// estate_format_error.rs: the estate-format store's error enum.

use super::EstateFormatVersion;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum EstateFormatError {
    MigrationRequired {
        current: EstateFormatVersion,
    },
    Unsupported {
        found: EstateFormatVersion,
        current: EstateFormatVersion,
    },
    Storage(String),
}
