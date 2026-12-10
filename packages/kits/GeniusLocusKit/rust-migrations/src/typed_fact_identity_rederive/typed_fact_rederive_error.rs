// Why a typed fact re-derive pass failed.

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TypedFactRederiveError {
    Storage(String),
}
