// EstateCoordinator: rebuilds a wing's lexicon, and builds it from a cohort already read.

use crate::signal_read::SignalReadError;
use crate::{EstateCoordinator, EstateHandle};
use corpus_kit_providers::wing_lexicon_store::{WingLexiconBuildReport, WingLexiconDocument, WingLexiconError, WingLexiconStore};

impl EstateCoordinator {
    pub fn rebuild_wing_lexicon(&self, handle: &EstateHandle, wing_id: &str,
                                now_secs: i64, max_documents: usize) -> Result<WingLexiconBuildReport, SignalReadError> {
        let eligible = self.wing_lexicon_eligible(handle, wing_id, max_documents)?;
        let cohort = self.wing_lexicon_documents(handle, &eligible)?;
        self.build_wing_lexicon(handle, wing_id, &cohort, &Self::wing_lexicon_membership(&eligible),
            now_secs, max_documents)
    }
    /// Build the wing's lexicon from a cohort already read: the cohort is
    /// loaded once per build, and the store's still-current checks re-read
    /// only the wing's admitted membership.
    pub(super) fn build_wing_lexicon(&self, handle: &EstateHandle, wing_id: &str, cohort: &[WingLexiconDocument],
                          membership: &[(String, i64)], now_secs: i64, max_documents: usize)
        -> Result<WingLexiconBuildReport, SignalReadError> {
        let corpus = self.corpus_for(handle)
            .ok_or_else(|| SignalReadError::Underlying("no corpus".into()))?;
        let (storage, _, _) = corpus.scoped_lsa_resources();
        let revision = Self::wing_lexicon_revision(cohort, wing_id);
        WingLexiconStore::new(storage).rebuild(wing_id, &revision, cohort, now_secs, max_documents, || {
            let current = self.wing_lexicon_eligible(handle, wing_id, max_documents)
                .map_err(|e| WingLexiconError::Storage(format!("{e:?}")))?;
            Ok(Self::wing_lexicon_membership(&current) == membership)
        }).map_err(|e| SignalReadError::Underlying(e.to_string()))
    }
}
