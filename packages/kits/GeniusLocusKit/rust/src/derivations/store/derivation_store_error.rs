//! `DerivationStoreError`: the derivation store's error.

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum DerivationStoreError {
    Invalid(String),
    Collision(String),
    SourceChanged,
    Storage(String),
}

impl std::fmt::Display for DerivationStoreError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result { write!(f, "{self:?}") }
}
impl std::error::Error for DerivationStoreError {}
