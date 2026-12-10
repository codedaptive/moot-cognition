//! `EstateCoordinator::recall_kg_facts`: Recall kg-fact rows for the estate addressed by `handle`.

use super::*;

impl EstateCoordinator {
    // MARK: - recall_kg_facts

    /// Recall kg-fact rows for the estate addressed by `handle`.
    ///
    /// Returns the kg-facts whose typed state is in declared Cluster A —
    /// active, pending, contested or accepted —
    /// ordered by `filed_at` ascending. Delegates to
    /// `Estate::all_kg_facts`, the estate-wide active read path.
    pub fn recall_kg_facts(
        &self,
        handle: &EstateHandle,
    ) -> Result<Vec<locus_kit::kg_fact::KGFact>, VerbDispatchError> {
        let estate = self.estate_for_verb(handle)?;
        estate.all_kg_facts().map_err(|e| remap("recall_kg_facts", "", e).into())
    }
}
