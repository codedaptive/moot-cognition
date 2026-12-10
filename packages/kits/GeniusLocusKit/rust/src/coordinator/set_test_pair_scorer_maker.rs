//! `EstateCoordinator::set_test_pair_scorer_maker`: Inject a counting pair-scorer factory for
//! cross-encoder tests.

use super::*;

impl EstateCoordinator {
    /// Inject a counting pair-scorer factory for cross-encoder tests.
    ///
    /// Replaces the production `PairScorerFactory` with `factory` for all
    /// subsequent `build_pair_scorer` calls on this coordinator. Allows
    /// integration tests to verify cold-load counting without Candle model
    /// assets. The seam is checked before any real factory call.
    ///
    /// Available when `test` or `feature = "test-seams"` is active.
    #[cfg(any(test, feature = "test-seams"))]
    pub fn set_test_pair_scorer_maker(
        &self,
        factory: Box<dyn Fn(&CrossEncoderProfile) -> Result<Arc<dyn PairScorer>, String> + Send + Sync>,
    ) {
        *self.test_pair_scorer_maker.borrow_mut() = Some(factory);
    }
}
