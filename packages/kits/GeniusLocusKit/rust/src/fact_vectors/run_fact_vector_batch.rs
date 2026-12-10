// fact_vectors/run_fact_vector_batch.rs — the span-encode duty's fact batch.

use corpus_kit::encoder::SpanEncoder;
use synapsekit::VectorStore;

use crate::coordinator::{EstateCoordinator, GeniusLocusKitError};
use crate::handle::EstateHandle;
use super::FactVectorBatchResult;
use super::storage_failure::storage_failure;

impl EstateCoordinator {
    /// The span-encode duty's fact batch, run after its drawer batch.
    ///
    /// First the retired-fact sweep: up to `limit` retired holders (bit 14
    /// set, in id order) have their rows deleted
    /// (`reclaim_retired_fact_vectors`), which needs no encoder. Then, when
    /// `encoder` is `Some`, up to `limit` active facts owed their vectors
    /// (bit 14 clear, in id order) are encoded and written
    /// (`encode_fact_vectors`).
    ///
    /// Each read runs after its own per-estate cursor: the holders after
    /// `retired_fact_sweep_cursors`, the owed facts after
    /// `fact_vector_cursors`. Each cursor then moves to the last id read,
    /// failures included. For the fact cursor, this batch has no cancellation point,
    /// so it attempts every fact it reads, and the last id read is the last fact
    /// attempted. A holder whose delete keeps failing, or a fact
    /// whose encode keeps failing, therefore stays in its set but is passed
    /// over until the cursor wraps: when the read after the cursor comes back
    /// short of `limit`, the end of the set was reached and the next batch
    /// starts at the lowest id again; when it comes back empty, this batch
    /// starts there at once. Nothing is skipped for good.
    pub fn run_fact_vector_batch(
        &self,
        handle: &EstateHandle,
        encoder: Option<&dyn SpanEncoder>,
        store: &VectorStore,
        limit: usize,
        now: i64,
    ) -> Result<FactVectorBatchResult, GeniusLocusKitError> {
        let sweep_cursor = self.retired_fact_sweep_cursors.borrow().get(handle).cloned();
        let mut sweep = self.reclaim_retired_fact_vectors(handle, store, limit, sweep_cursor.as_deref())?;
        if sweep.read == 0 && sweep_cursor.is_some() {
            sweep = self.reclaim_retired_fact_vectors(handle, store, limit, None)?;
        }
        {
            let mut cursors = self.retired_fact_sweep_cursors.borrow_mut();
            match sweep.last_id {
                Some(last) if sweep.read >= limit => {
                    cursors.insert(handle.clone(), last);
                }
                _ => {
                    cursors.remove(handle);
                }
            }
        }
        let (reclaimed, swept_failed) = (sweep.reclaimed, sweep.failed);
        let Some(encoder) = encoder else {
            return Ok(FactVectorBatchResult { encoded: 0, reclaimed, failed: swept_failed });
        };
        // No open fence: this batch
        // is synchronous under `&self`, and `close` needs `&mut self`, so no
        // close can land between the sweep and this estate lookup.
        let estate = self.estate_for(handle)?;
        let cursor = self.fact_vector_cursors.borrow().get(handle).cloned();
        let mut pending = estate
            .fact_vector_debt_batch(limit, cursor.as_deref())
            .map_err(|e| storage_failure("fact_vector_debt_batch", e))?;
        if pending.is_empty() && cursor.is_some() {
            pending = estate
                .fact_vector_debt_batch(limit, None)
                .map_err(|e| storage_failure("fact_vector_debt_batch", e))?;
        }
        {
            let mut cursors = self.fact_vector_cursors.borrow_mut();
            match pending.last() {
                Some(last) if pending.len() >= limit => {
                    cursors.insert(handle.clone(), last.id.clone());
                }
                _ => {
                    cursors.remove(handle);
                }
            }
        }
        let (encoded, failed) = self.encode_fact_vectors(handle, &pending, encoder, store, now)?;
        Ok(FactVectorBatchResult { encoded, reclaimed, failed: swept_failed + failed })
    }
}
