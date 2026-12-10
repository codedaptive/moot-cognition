// EstateCoordinator::wing_lexicon_owed_wings: the wings whose lexicon is not current, marked dirty.

use crate::signal_read::SignalReadError;
use crate::{EstateCoordinator, EstateHandle};
use corpus_kit_providers::wing_lexicon_store::WingLexiconStore;

impl EstateCoordinator {
    /// Compare current admitted source revisions at a bounded duty boundary.
    /// Audit mutations dirty the census; this hook marks changed generations
    /// unavailable and feeds one wing per QueueKit batch.
    pub(crate) fn wing_lexicon_owed_wings(&self, handle: &EstateHandle,
                                          now_secs: i64) -> Result<Vec<String>, SignalReadError> {
        let corpus = self.corpus_for(handle)
            .ok_or_else(|| SignalReadError::Underlying("no corpus".into()))?;
        let (storage, _, _) = corpus.scoped_lsa_resources();
        let store = WingLexiconStore::new(storage);
        let mut owed = Vec::new();
        let budget = self.wing_lexicon_budget();
        for (wing_id, _) in self.scoped_lsa_wings(handle)? {
            let cohort = self.wing_lexicon_cohort(handle, &wing_id, budget)?;
            let revision = Self::wing_lexicon_revision(&cohort, &wing_id);
            if !store.is_current(&wing_id, &revision)
                .map_err(|e| SignalReadError::Underlying(e.to_string()))? {
                let reason = if cohort.len() < 3 { "insufficientCohort" }
                    else if cohort.len() > budget { "budgetExceeded" } else { "changedCohort" };
                store.mark_dirty(&wing_id, reason, now_secs)
                    .map_err(|e| SignalReadError::Underlying(e.to_string()))?;
                owed.push(wing_id);
            }
        }
        Ok(owed)
    }
}
