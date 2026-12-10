//! Test seam: build the recall lane's span encoder without model assets.
//! Compiled only under `cfg(test)` or the `test-seams` feature.

use std::sync::Arc;

use corpus_kit::encoder::{EncoderError, EncoderModelSpec, PlacementUnit, SpanEncoder};

use super::EstateCoordinator;

impl EstateCoordinator {
    /// The test-only recall-lane load; the shipped build never calls it.
    /// From now on `activate_span_encoder` builds the encoder through `maker`
    /// (the model's spec and `encoder.compute_unit`) instead of
    /// `SpanEncoderFactory`, after its directory probe; what `maker` returns
    /// is the load's outcome, a lane-fatal error included.
    pub fn set_test_span_encoder_maker(
        &self,
        maker: Box<dyn Fn(&EncoderModelSpec, PlacementUnit) -> Result<Arc<dyn SpanEncoder>, EncoderError> + Send + Sync>,
    ) {
        *self.test_span_encoder_maker.borrow_mut() = Some(maker);
    }
}
