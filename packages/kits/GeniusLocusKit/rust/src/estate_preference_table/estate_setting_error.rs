// EstateSettingError: a refused or failed estate setting write.

/// A refused or failed estate setting write.
#[derive(Debug, Clone, PartialEq)]
pub enum EstateSettingError {
    /// The key is not in [`EstateSettingKeys`]; nothing was written.
    NotASetting(String),
    /// The storage error.
    Storage(String),
}

impl std::fmt::Display for EstateSettingError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::NotASetting(key) => write!(f, "'{key}' is not an estate setting"),
            Self::Storage(reason) => write!(f, "{reason}"),
        }
    }
}

impl std::error::Error for EstateSettingError {}
