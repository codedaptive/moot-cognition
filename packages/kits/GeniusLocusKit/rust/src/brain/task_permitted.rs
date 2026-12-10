//! Whether a preferred-worker task's work may run on an estate.

use crate::{EstateCoordinator, EstateHandle};

impl EstateCoordinator {
    /// The fact-extraction task asks the build gate (`fact_extraction_permitted`);
    /// every other task reads its `feature_preference.<taskId>` row.
    pub(crate) fn task_permitted(&self, handle: &EstateHandle, task_id: &str) -> Result<bool, String> {
        if task_id == "fact-extraction" {
            return self.fact_extraction_permitted(handle);
        }
        Ok(self.feature_preference(handle, task_id)?.enabled)
    }
}
