// fact_vectors/fact_vector_batch_result.rs — the outcome of one fact batch of the span-encode duty.
/// Outcome of one fact batch of the span-encode duty.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct FactVectorBatchResult {
    /// Facts whose two rows were written and whose bit 14 was set.
    pub encoded: usize,
    /// Retired facts whose rows were deleted and whose bit 14 was cleared.
    pub reclaimed: usize,
    /// Facts that failed to encode or write (bit stays clear, retried by a
    /// later batch) plus retired facts whose delete failed (bit stays set).
    pub failed: usize,
}
