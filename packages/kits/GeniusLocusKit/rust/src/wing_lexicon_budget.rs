//! The wing-lexicon document budget: the largest admitted cohort a wing
//! lexicon is built for, held per coordinator.
//!
//! Every wing-lexicon reader takes its budget from `wing_lexicon_budget`: the
//! duty census (`wing_lexicon_owed_wings`), the duty batch
//! (`run_wing_lexicon_batch`), the import tail (`rebuild_derived_signals`),
//! the term read (`query_wing_lexicon`) and the signal read (`query_signal`).
//! It starts at `WING_LEXICON_MAX_DOCUMENTS`; only the test seam changes it,
//! so a test can cross the budget with a few sources instead of thousands.
use crate::EstateCoordinator;
use std::sync::atomic::Ordering;

impl EstateCoordinator {
    /// The wing-lexicon document budget every wing-lexicon reader uses.
    /// `WING_LEXICON_MAX_DOCUMENTS` unless a test lowered it.
    pub(crate) fn wing_lexicon_budget(&self) -> usize {
        self.wing_lexicon_budget.load(Ordering::Relaxed)
    }

    /// Test seam: sets this coordinator's wing-lexicon document budget, which
    /// every wing-lexicon reader then uses. Compiled only under `cfg(test)` or the
    /// `test-seams` feature: AriaMcpKit's test builds reach it through the genius-locus-kit
    /// entry in its `[dev-dependencies]` (`AriaMcpKit/rust/Cargo.toml`),
    /// which enables `test-seams`; its product `[dependencies]` entry
    /// does not enable it.
    ///
    /// Panics if `documents` is below 3, the smallest cohort a lexicon is
    /// built for.
    #[cfg(any(test, feature = "test-seams"))]
    pub fn set_wing_lexicon_budget_for_tests(&self, documents: usize) {
        assert!(documents >= 3, "wing-lexicon budget must be at least 3 documents, got {documents}");
        self.wing_lexicon_budget.store(documents, Ordering::Relaxed);
    }
}

#[cfg(test)]
#[path = "wing_lexicon_budget_tests.rs"]
mod tests;
