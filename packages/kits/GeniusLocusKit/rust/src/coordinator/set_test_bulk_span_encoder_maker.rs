//! `EstateCoordinator::set_test_bulk_span_encoder_maker`: Test seam setter for
//! `test_bulk_span_encoder_maker`.

use super::*;

impl EstateCoordinator {
    /// Test seam setter for `test_bulk_span_encoder_maker`.
    #[cfg(any(test, feature = "test-seams"))]
    pub fn set_test_bulk_span_encoder_maker(
        &self,
        maker: Box<dyn Fn(&corpus_kit::encoder::EncoderModelSpec, corpus_kit::encoder::PlacementUnit) -> Result<Arc<dyn SpanEncoder>, corpus_kit::encoder::EncoderError> + Send + Sync>,
    ) {
        *self.test_bulk_span_encoder_maker.borrow_mut() = Some(maker);
    }
}
