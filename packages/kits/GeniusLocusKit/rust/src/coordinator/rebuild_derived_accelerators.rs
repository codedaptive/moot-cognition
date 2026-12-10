//! `EstateCoordinator::rebuild_derived_accelerators`: Synchronously refreshes storage-backed
//! estates or rebuilds bare estates in place, deterministically in `now_millis`.

use super::*;

impl EstateCoordinator {
    /// Synchronously refreshes storage-backed estates or rebuilds bare estates
    /// in place, deterministically in `now_millis`. A joined refresh at a different
    /// clock is followed by another request to the same owner until the installed
    /// tier's decay is computed at `now_millis`.
    /// Frozen handles rebuild their in-memory tier without publishing a matrix
    /// generation or flushing vector sidecars.
    /// Refuses stale/closed handles with `EstateNotOpen` and quiesced/draining
    /// estates with `EstateQuiesced`.
    /// Serving hosts use request_matrix_refresh and wait outside their mutex.
    pub fn rebuild_derived_accelerators(
        &mut self, handle: &EstateHandle, now_millis: i64,
    ) -> Result<(), VerbDispatchError> {
        // A recall's cached fetch never outlives this write.
        self.bump_recall_generation(handle);
        if self.storages.contains_key(handle) {
            loop {
                let (_, ticket) = self.request_matrix_refresh(handle, now_millis, Default::default(), false)?;
                let tier = ticket.wait().map_err(|reason| VerbError::UnderlyingEstateFailure {
                    verb: "rebuild_derived_accelerators".into(), reason
                })?;
                if tier.as_ref().is_some_and(|tier| tier.decayed_as_of_ms == now_millis) {
                    break;
                }
                // A coalesced pass may use another caller's clock. Reuse the same
                // owner until it has recomputed and installed decay at our clock.
            }
        } else {
            // Bare in-memory estates have no persistence owner.
            let log = self.current_audit_log(handle)?;
            let drawers = self.estate_for_verb(handle)?.all_drawers().map_err(|e|
                VerbDispatchError::from(remap("rebuild_derived_accelerators", &uuid_to_str(&handle.estate_uuid), e)))?;
            let times = drawers.iter().filter_map(|d| uuid::Uuid::parse_str(&d.id).ok().map(|id|
                (crate::audit::EntryUUID(id.as_u128().to_be_bytes()), d.event_time))).collect();
            let mut tier = crate::matrix::MatrixTier::full_rebuild(&log, &times);
            tier.co_occurrence_decayed = crate::matrix::MatrixTier::decayed_co_occurrence(&log, now_millis);
            tier.temporal_causality_decayed = crate::matrix::MatrixTier::rebuild_temporal_from_with_decay(
                &log, substrate_types::hlc::HLC::ZERO, &times, Some(now_millis)).temporal_causality_decayed;
            tier.decayed_as_of_ms = now_millis;
            self.register_matrix_tier(handle, tier);
        }
        // R-9 frozen rebuilds perform no writes, including sidecar flushes (S-100).
        if !self.matrix_frozen_handles.contains(handle) {
            if let Some(vs) = self.vector_stores.get(handle) { let _ = vs.flush(); }
        }
        Ok(())
    }
}
