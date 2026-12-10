//! `EstateCoordinator::mutate`: Apply a named mutation to a drawer.

use super::*;

impl EstateCoordinator {
    // MARK: - mutate

    /// Apply a named mutation to a drawer. Delegates to `Estate::mutate`,
    /// which handles every kind: `Confirm` moves the confirmation axis to
    /// `UserConfirmed`; the state-axis kinds (Reject/Contest/Resolve/
    /// Supersede/Revive/Accept) drive the lifecycle automaton, each guarded
    /// by its legal source state. A gate violation surfaces as a substrate
    /// error that `remap` translates.
    pub fn mutate(
        &self,
        handle: &EstateHandle,
        row_id: &str,
        kind: MutationKind,
        payload: Option<&str>,
    ) -> Result<(), VerbDispatchError> {
        // A recall's cached fetch never outlives this write.
        self.bump_recall_generation(handle);
        let estate = self.estate_for_verb(handle)?;
        let previous = estate.drawer_by_id(row_id)
            .map_err(|e| remap("mutate", &uuid_to_str(&handle.estate_uuid), e))?;
        estate.mutate(row_id, kind, payload)
            .map_err(|e| remap("mutate", &uuid_to_str(&handle.estate_uuid), e))?;
        let current = estate.drawer_by_id(row_id)
            .map_err(|e| remap("mutate", &uuid_to_str(&handle.estate_uuid), e))?;
        let now = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_millis() as i64).unwrap_or(0);
        self.fold_derived_source_mutation(handle, previous.as_ref(), current.as_ref(), now)
    }
}
