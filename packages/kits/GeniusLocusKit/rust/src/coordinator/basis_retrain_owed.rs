//! `EstateCoordinator::basis_retrain_owed`: Whether the estate's corpus owes a basis retrain (never
//! trained, or grown past the gate since training); `false` for a locus-only estate.

use super::*;

impl EstateCoordinator {
    /// Whether the estate's corpus owes a basis retrain (never trained, or
    /// grown past the gate since training); `false` for a locus-only estate.
    /// A handle not in the registry (closed, never opened, or mid-close) or
    /// with no Corpus registered answers `Ok(false)` without throwing. The
    /// registry is checked first because `close` drops the Corpus after the
    /// registry entry. The duty census's retrain step (`count_duty_debt`)
    /// reads `false` as 0 for an open estate with no Corpus; neither it nor
    /// `drain_statuses_at` reads a stale handle, since both refuse one with
    /// `EstateNotOpen` first.
    pub fn basis_retrain_owed(&self, handle: &EstateHandle) -> Result<bool, VerbDispatchError> {
        let (true, Some(corpus)) = (self.registry.contains_key(handle), self.corpus_kits.get(handle))
        else {
            return Ok(false);
        };
        corpus.basis_retrain_owed().map_err(|e| {
            VerbDispatchError::Verb(VerbError::UnderlyingEstateFailure {
                verb: "basis_retrain_owed".to_string(),
                reason: format!("{e:?}"),
            })
        })
    }
}
