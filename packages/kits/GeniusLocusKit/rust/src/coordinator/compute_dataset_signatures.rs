//! `EstateCoordinator::compute_dataset_signatures`: Patch the fixed dataset signatures through the
//! mounted estate.

use super::*;

impl EstateCoordinator {
    /// Patch the fixed dataset signatures through the mounted estate. The
    /// caller may treat a failure as non-fatal after filing, but it cannot use
    /// a raw `Estate` to bypass the GLK handle gate.
    pub fn compute_dataset_signatures(
        &self,
        handle: &EstateHandle,
        drawer_id: &str,
        columns: &[DatasetColumnSummary],
        column_stats: &HashMap<String, ColumnStats>,
        sampled_rows: &[StorageRow],
    ) -> Result<Drawer, VerbDispatchError> {
        let estate = self.estate_for_verb(handle)?;
        crate::dataset_signatures::compute_dataset_signatures(
            estate,
            drawer_id,
            columns,
            column_stats,
            sampled_rows,
        )
        .map_err(|error| {
            remap(
                "compute_dataset_signatures",
                &uuid_to_str(&handle.estate_uuid),
                error,
            )
            .into()
        })
    }
}
