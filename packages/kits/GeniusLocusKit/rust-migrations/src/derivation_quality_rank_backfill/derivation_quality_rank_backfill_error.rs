//! Why a quality-rank backfill pass stopped.

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum DerivationQualityRankBackfillError {
    Storage(String),
}
