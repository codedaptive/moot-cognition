//! The one place the build decides whether fact-extraction work runs or is
//! owed. The shipped build runs none: the permit is false and no estate
//! setting sets it, so a stored `fact_extraction = "on"` or an enabled
//! `feature_preference.fact-extraction` row cannot reopen it.

use crate::{EstateCoordinator, EstateHandle};

impl EstateCoordinator {
    /// Whether fact-extraction work may run on `handle`: false unless the
    /// build permit is set, then the estate's `feature_preference.fact-extraction`
    /// row (absent reads disabled). The I-27 `fact_extraction` setting is not
    /// read here.
    pub(crate) fn fact_extraction_permitted(&self, handle: &EstateHandle) -> Result<bool, String> {
        if !self.fact_extraction_permit.get() {
            return Ok(false);
        }
        Ok(self.feature_preference(handle, "fact-extraction")?.enabled)
    }
}
