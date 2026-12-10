// EstateCoordinator: a wing's admitted cohort, its membership, its source documents and its revision.

use crate::signal_read::SignalReadError;
use crate::{EstateCoordinator, EstateHandle};
use corpus_kit::content::content_digest;
use corpus_kit_providers::wing_lexicon_store::WingLexiconDocument;

impl EstateCoordinator {
    /// The wing's admitted drawers from the drawer rows alone, in id order,
    /// one past `max_documents` kept so an over-budget wing still reads as
    /// over budget: callers that need only the membership stop here.
    pub(super) fn wing_lexicon_eligible(&self, handle: &EstateHandle, wing_id: &str,
                             max_documents: usize) -> Result<Vec<locus_kit::drawer::Drawer>, SignalReadError> {
        let estate = self.estate_for(handle).map_err(|e| SignalReadError::Underlying(format!("{e:?}")))?;
        // One node read for the wing, never the whole wing list per call: the
        // census calls this once per wing, so listing every wing each time would be quadratic.
        let wing_uuid = uuid::Uuid::parse_str(wing_id).map_err(|_| SignalReadError::Underlying("invalid wing ID".into()))?;
        let nodes = estate.node_store().ok_or_else(|| SignalReadError::Underlying("no node store".into()))?;
        let wing_name = nodes.get_node(wing_uuid).map_err(|e| SignalReadError::Underlying(format!("{e:?}")))?
            .filter(|n| n.depth == 1 && n.tombstoned_hlc.is_none())
            .map(|n| n.display_name)
            .ok_or_else(|| SignalReadError::Underlying("invalid wing ID".into()))?;
        // The wing's own drawers in one indexed query (its rooms and chests),
        // never a page walk of the whole estate per wing. Sorted by id so the
        // membership revision is stable; one document past the budget is kept so
        // an over-budget wing still reads as `budgetExceeded` to the census.
        let mut drawers = estate.drawers_in_wing(&wing_name)
            .map_err(|e| SignalReadError::Underlying(format!("{e:?}")))?;
        drawers.sort_by(|a, b| a.id.cmp(&b.id));
        Ok(drawers.into_iter().filter(Self::wing_lexicon_admits).take(max_documents + 1).collect())
    }
    /// Whether a drawer is admitted to a wing lexicon cohort: a live drawer
    /// in state 3 or below at sensitivity 0 or 16.
    pub(super) fn wing_lexicon_admits(drawer: &locus_kit::drawer::Drawer) -> bool {
        let state = drawer.adjective_bitmap & 0x3f;
        let sensitivity = (drawer.adjective_bitmap >> 6) & 0x3f;
        state <= 3 && (sensitivity == 0 || sensitivity == 16) && drawer.tombstoned_at.is_none()
    }
    /// The wing's admitted membership (id, state, tier per admitted drawer,
    /// in id order): what a rebuild's still-current check compares, one
    /// indexed wing read and no second resolution of every source record. A
    /// drawer's content is immutable per id (`LocusDrawerContentSource`), so
    /// the same membership is the same cohort.
    pub(super) fn wing_lexicon_membership(eligible: &[locus_kit::drawer::Drawer]) -> Vec<(String, i64)> {
        eligible.iter().map(|d| (d.id.clone(), d.adjective_bitmap & 0xfff)).collect()
    }
    /// Resolve the eligible drawers' source text; a drawer with no source
    /// record is left out. An attached corpus builds the records from these
    /// rows with no further read; a standalone one reads its source once for
    /// the whole wing (`cohort_records`).
    pub(super) fn wing_lexicon_documents(&self, handle: &EstateHandle, eligible: &[locus_kit::drawer::Drawer])
        -> Result<Vec<WingLexiconDocument>, SignalReadError> {
        let corpus = self.corpus_for(handle).ok_or_else(|| SignalReadError::Underlying("no corpus".into()))?;
        let records = crate::cohort_records::cohort_records(eligible, &corpus)
            .map_err(|e| SignalReadError::Underlying(format!("{e:?}")))?;
        let mut output = Vec::new();
        for drawer in eligible {
            if let Some(record) = records.get(&drawer.id) {
                output.push(WingLexiconDocument { id: record.id.clone(), revision: record.revision,
                    digest: record.digest.clone(), text: record.effective_dense_text().to_string(),
                    raw_state: (drawer.adjective_bitmap & 0x3f) as i64,
                    raw_sensitivity: ((drawer.adjective_bitmap >> 6) & 0x3f) as i64 });
            }
        }
        Ok(output)
    }
    pub(crate) fn wing_lexicon_cohort(&self, handle: &EstateHandle, wing_id: &str,
                           max_documents: usize) -> Result<Vec<WingLexiconDocument>, SignalReadError> {
        let eligible = self.wing_lexicon_eligible(handle, wing_id, max_documents)?;
        self.wing_lexicon_documents(handle, &eligible)
    }
    pub(crate) fn wing_lexicon_revision(cohort: &[WingLexiconDocument], wing_id: &str) -> String {
        let identities = cohort.iter().map(|d| format!("{}:{}:{}:{}:{}", d.id, d.revision, d.digest,
            d.raw_state, d.raw_sensitivity)).collect::<Vec<_>>().join("\n");
        content_digest(&format!("{}\n{identities}", wing_id.to_lowercase()))
    }
}
