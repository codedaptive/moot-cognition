// EstateCoordinator::build_pair_scorer: builds a scorer from a checked model directory on a lane's unit.

#[cfg(feature = "cross-encoder")]
use std::sync::Arc;

#[cfg(feature = "cross-encoder")]
use corpus_kit::encoder::{CrossEncoderProfile, PairScorer};

use crate::coordinator::EstateCoordinator;
#[cfg(feature = "cross-encoder")]
use crate::encoder_compute_units::EncoderLane;

impl EstateCoordinator {
    /// Build the scorer from `directory` on `lane`'s compute unit (the seam
    /// when injected, else the production `PairScorerFactory`). The error text
    /// is for the log only; the lane reports `temporarily_unavailable`.
    #[cfg(feature = "cross-encoder")]
    pub(super) fn build_pair_scorer(
        &self,
        directory: &std::path::Path,
        profile: &CrossEncoderProfile,
        lane: EncoderLane,
    ) -> Result<Arc<dyn PairScorer>, String> {
        // The coordinator is single-threaded under its lock in tests, so the
        // RefCell borrow is always exclusive.
        #[cfg(any(test, feature = "test-seams"))]
        if let Some(ref factory) = *self.test_pair_scorer_maker.borrow() {
            return factory(profile);
        }
        let unit = self.encoder_compute_units().unit_for(lane);
        let loaded = match &self.runtime_accounting_context {
            Some(context) => corpus_kit_providers::PairScorerFactory::make_with_runtime_accounting(profile, directory, context, unit),
            None => corpus_kit_providers::PairScorerFactory::make_with_batch(
                profile, directory, corpus_kit::encoder::DEFAULT_PAIR_BATCH_SIZE, unit),
        };
        loaded.map(|scorer| Arc::from(scorer) as Arc<dyn PairScorer>).map_err(|e| format!("{e}"))
    }
}
