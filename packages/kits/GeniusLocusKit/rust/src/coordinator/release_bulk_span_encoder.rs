//! `EstateCoordinator::release_bulk_span_encoder`: Release the bulk lanes' own span encoder for
//! `handle`, if one is held: its lane finished (the span-encode queue is empty, or the fact-vector
//! pass ended), so the second program is not kept idle.

use super::*;

impl EstateCoordinator {
    /// Release the bulk lanes' own span encoder for `handle`, if one is held:
    /// its lane finished (the span-encode queue is empty, or the fact-vector
    /// pass ended), so the second program is not kept idle. A lane still
    /// running holds its reference until it returns; the next bulk request
    /// builds it again.
    pub fn release_bulk_span_encoder(&self, handle: &EstateHandle) {
        if self.bulk_span_encoders.borrow_mut().remove(handle).is_some() {
            eprintln!(
                "mootx01 encoder: estate {} released the bulk-lane span encoder, its lane is idle",
                uuid_to_str(&handle.estate_uuid)
            );
        }
    }
}
