//! Why an outcome spelling pass stopped.

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum DerivationOutcomeSpellingError {
    Storage(String),
}
