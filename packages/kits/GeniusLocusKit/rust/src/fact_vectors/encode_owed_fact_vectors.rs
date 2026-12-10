// fact_vectors/encode_owed_fact_vectors.rs — pays every owed fact in one call, composed from the paged
// steps in `fact_vector_pass_steps.rs`.

use crate::coordinator::{EstateCoordinator, GeniusLocusKitError};
use crate::handle::EstateHandle;

impl EstateCoordinator {
    /// Pay every owed fact now: the fact pass that ends the reindex and every
    /// import tail (VaultKit's vault import calls this; AriaMcpKit
    /// `run_reindex_responsive` and the JSON import tail run its paged steps
    /// under their shared coordinator lock). Walks the retired holders once
    /// in id order, `encoder_batch` per page, deleting their rows, then walks
    /// the whole fact debt once in id order, `encoder_batch` facts per
    /// encoder call. Each walk resumes after the last id of each page, so a
    /// holder whose delete fails or a fact whose encode fails does not hold
    /// back the ones behind it (it stays in its set for the duty).
    /// Loads the span encoder when the estate is provisioned for one and
    /// none is registered yet, as the duty does. No vector store, or no
    /// encoder after that attempt: returns 0 and the facts stay owed. A
    /// lane-fatal encode error turns the lane off and ends the walk
    /// (`encode_owed_fact_vector_page`); the facts not paid stay owed.
    ///
    /// Fact rows, like drawer span rows, are written at the model's serving
    /// generation (`write_span_vectors`); no shadow generation is involved.
    ///
    /// Returns the number of facts whose vectors were written. A handle that
    /// is not open fails with `EstateNotOpen`: this is a writer, so it never
    /// answers "nothing paid" for an estate it cannot reach.
    ///
    /// Composed from the three paged steps
    /// (`prepare_fact_vector_pass`, `sweep_retired_fact_vector_page`,
    /// `encode_owed_fact_vector_page`) in one call. A caller that shares the
    /// coordinator behind a lock (AriaMcpKit `run_reindex_responsive`) runs
    /// the same steps itself, taking the lock once per page.
    pub fn encode_owed_fact_vectors(
        &mut self,
        handle: &EstateHandle,
        now: i64,
    ) -> Result<usize, GeniusLocusKitError> {
        self.estate_for(handle)?;
        self.prepare_fact_vector_pass(handle)?;
        let mut sweep_cursor: Option<String> = None;
        while let Some(next) = self.sweep_retired_fact_vector_page(handle, sweep_cursor.as_deref())?.next_cursor {
            sweep_cursor = Some(next);
        }
        let mut encoded = 0usize;
        let mut cursor: Option<String> = None;
        let pass = loop {
            let page = match self.encode_owed_fact_vector_page(handle, cursor.as_deref(), now) {
                Ok(page) => page,
                Err(error) => break Err(error),
            };
            encoded += page.encoded;
            match page.next_cursor {
                Some(next) => cursor = Some(next),
                None => break Ok(encoded),
            }
        };
        // However the pass ends (done or a failed page), the bulk lanes' own
        // span encoder (held only when the two compute units differ) is not
        // kept idle.
        self.release_bulk_span_encoder(handle);
        pass
    }
}
