// estate_maintenance_reader/estate_maintenance_reader_impl.rs
//
// Inherent impl of `EstateMaintenanceReader`.

use genius_locus_kit::{EstateCoordinator, EstateHandle};

use super::EstateMaintenanceReader;
use super::maintenance_scan_cap::MAINTENANCE_SCAN_CAP;

impl<'a> EstateMaintenanceReader<'a> {
    /// Construct the adapter over the addressed estate.
    ///
    /// `now` is the deterministic epoch-seconds timestamp for age computations.
    /// Passed at construction; not derived from the system clock.
    ///
    /// Construction is cheap: no coordinator calls are made here. All reads
    /// happen in `scan()` at bounded cost.
    pub fn new(
        coordinator: &'a EstateCoordinator,
        handle: &'a EstateHandle,
        now: i64,
    ) -> Self {
        EstateMaintenanceReader { coordinator, handle, now, scan_cap: MAINTENANCE_SCAN_CAP }
    }
}
