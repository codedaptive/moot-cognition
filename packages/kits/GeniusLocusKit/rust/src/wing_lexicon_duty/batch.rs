// EstateCoordinator::run_wing_lexicon_batch: the wing-lexicon duty batch.

use crate::signal_read::SignalReadError;
use crate::{EstateCoordinator, EstateHandle};

impl EstateCoordinator {
    /// The wing-lexicon duty batch: build the first wing the duty census
    /// counts owed (`duty_owed_scopes`) whose cohort is 3 to the coordinator's
    /// `wing_lexicon_budget` sources, from one cohort read. A wing
    /// outside that range, or whose build is refused, stays owed and is set
    /// aside until the duty is counted fresh; a built wing leaves the
    /// census's list. Returns the wings built (0 or 1).
    pub(crate) fn run_wing_lexicon_batch(&self, handle: &EstateHandle, now_millis: i64)
        -> Result<usize, SignalReadError> {
        use crate::brain::duty_queue::DutyKind;
        let owed = self.duty_owed_scopes(handle, DutyKind::WingLexicon, now_millis)
            .map_err(|e| SignalReadError::Underlying(format!("{e:?}")))?;
        let budget = self.wing_lexicon_budget();
        for wing_id in owed {
            let eligible = self.wing_lexicon_eligible(handle, &wing_id, budget)?;
            let cohort = self.wing_lexicon_documents(handle, &eligible)?;
            if !(3..=budget).contains(&cohort.len()) {
                self.duty_scope_refused(handle, DutyKind::WingLexicon, &wing_id);
                continue;
            }
            let report = self.build_wing_lexicon(handle, &wing_id, &cohort,
                &Self::wing_lexicon_membership(&eligible), now_millis / 1000, budget)?;
            if report.completed {
                self.duty_scope_paid(handle, DutyKind::WingLexicon, &wing_id);
                return Ok(1);
            }
            self.duty_scope_refused(handle, DutyKind::WingLexicon, &wing_id);
        }
        Ok(0)
    }
}
