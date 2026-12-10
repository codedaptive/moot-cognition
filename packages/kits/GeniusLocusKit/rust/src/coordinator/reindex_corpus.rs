//! `EstateCoordinator::reindex_corpus`: Rebuild every derived lane of the estate's corpus (BM25 and
//! dense) from the current content.

use super::*;

impl EstateCoordinator {
    /// Rebuild every derived lane of the estate's corpus (BM25 and dense)
    /// from the current content. A no-op (returns `true`
    /// — nothing to skip) when no corpus is registered for the estate
    /// (locus-only estate).
    ///
    /// Returns `Ok(true)` for a full retrain, `Ok(false)` when the
    /// document/time backstop was reached and the serving basis was kept
    /// (DEGRADED). Callers must not advance a vocabulary baseline on
    /// `Ok(false)` — see `bounded_retraining::reindex_with_settings`.
    ///
    /// The retrain is bracketed by `basis_retrain_began` and
    /// `basis_retrain_ended` on every exit, so one call raises the recall
    /// generation by exactly 2 and a recall cached during it never serves
    /// after it.
    pub fn reindex_corpus(&self, handle: &EstateHandle, now: i64) -> Result<bool, VerbDispatchError> {
        self.basis_retrain_began(handle);
        let Some(corpus) = self.corpus_kits.get(handle) else {
            self.record_retrain_outcome(handle, true);
            self.basis_retrain_ended(handle);
            return Ok(true);
        };
        // moot_rebuild_status span: the basis retrain + re-embed window.
        // Closed on every exit path below.
        let span = self.open_derived_rebuild_span(handle);
        let outcome = crate::brain::bounded_retraining::reindex_with_budget_reporting(
            corpus, now, &self.retraining_budget(), &|progress| self.record_rebuild_progress(handle, progress.clone()));
        self.close_derived_rebuild_span(handle, span);
        let complete = outcome.map_err(|e| {
            self.basis_retrain_ended(handle);
            VerbDispatchError::Verb(VerbError::UnderlyingEstateFailure {
                verb: "reindex_corpus".to_string(),
                reason: format!("{e:?}"),
            })
        })?;
        self.record_retrain_outcome(handle, complete);
        self.basis_retrain_ended(handle);
        // The per-wing maintenance gate owns scoped LSA. RI drift alone must
        // not force every wing to rebuild.
        Ok(complete)
    }
}
