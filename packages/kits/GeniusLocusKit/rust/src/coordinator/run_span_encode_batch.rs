//! `EstateCoordinator::run_span_encode_batch`: One `spanEncode` cycle for `handle` (contract sheet
//! §10): the bulk lane's encoder (`span_encoder_for_lane`), the estate's VectorStore and the
//! provisioned `encoder_batch`, resolved here so the resident supplies only the handle and the
//! clock (`now_millis`, stamped on every span row).

use super::*;

impl EstateCoordinator {
    /// One `spanEncode` cycle for `handle` (contract sheet §10): the bulk
    /// lane's encoder (`span_encoder_for_lane`), the estate's VectorStore and the provisioned
    /// `encoder_batch`, resolved here so the resident supplies only the
    /// handle and the clock (`now_millis`, stamped on every span row). No
    /// VectorStore registered → nothing to write → 0. Returns the units
    /// paid: drawers encoded, plus facts encoded and retired facts whose
    /// vectors were deleted (the fact batch). Leaves the duty census alone:
    /// `drain_duty`, which runs this batch, settles the span-encode count from
    /// what the batch paid.
    pub fn run_span_encode_batch(&mut self, handle: &EstateHandle, now_millis: i64) -> Result<i64, String> {
        let Some(store) = self.vector_stores.get(handle).cloned() else {
            return Ok(0);
        };
        // No encoder registered (the model was absent or failed to load when
        // the estate opened, or no active encoder is recorded): attempt
        // activation before walking the bit-27 debt, so a model that arrives
        // later is picked up on the next cycle. The retry reads the recorded
        // encoder_models row and never seeds one; with no active row the lane
        // stays off and the debt stays owed. A failed attempt is a clean
        // skip; the directory probe runs before any model load, so retrying
        // is free. While the lane is dead for this open activation returns at
        // once, and `span_encoder_for_lane` hands out no encoder.
        if !self.span_encoders.contains_key(handle) {
            self.activate_span_encoder_if_provisioned(handle, false).map_err(|e| format!("{e:?}"))?;
        }
        // A bulk lane: the encoder on `encoder.bulk_compute_unit` (the recall
        // lane's own while the two units match), none while the lane is dead.
        // The recall lane's may have been registered raw
        // (`register_span_encoder`); `run_span_encode_batch_with` watches it.
        let encoder = self.span_encoder_for_lane(handle, crate::encoder_compute_units::EncoderLane::Bulk);
        let limit = self.provisioned_encoder_batch(handle);
        self.run_span_encode_batch_with(handle, encoder.as_deref(), &store, limit, now_millis)
    }
}
