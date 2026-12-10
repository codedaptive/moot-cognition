//! `EstateCoordinator::activate_span_encoder_if_provisioned`: Activate the span encoder when the
//! estate's embedding provider is provisioned as the encoder; a no-op otherwise.

use super::*;

impl EstateCoordinator {
    /// Activate the span encoder when the estate's embedding provider is
    /// provisioned as the encoder; a no-op otherwise. The span-encode cycle
    /// (`run_span_encode_batch`) and the fact-vector pass
    /// (`prepare_fact_vector_pass`) call it when no encoder is registered
    /// yet, with `seed_if_absent` false: they read the recorded row and never
    /// create one, so an estate with no active encoder recorded keeps its
    /// lane off.
    pub(crate) fn activate_span_encoder_if_provisioned(
        &mut self,
        handle: &EstateHandle,
        seed_if_absent: bool,
    ) -> Result<(), GeniusLocusKitError> {
        let provisioned = matches!(
            self.estate_for(handle)?.meta(Self::EMBEDDING_PROVIDER_META_KEY),
            Ok(Some(ref id)) if id == Self::ENCODER_PROVIDER_ID
        );
        if provisioned {
            self.activate_span_encoder(handle, seed_if_absent);
        }
        Ok(())
    }
}
