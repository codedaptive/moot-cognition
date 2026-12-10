// maintenance_cycle/default_for_maintenance_policy.rs
//
// `Default` for `MaintenancePolicy`.

use super::MaintenancePolicy;

impl Default for MaintenancePolicy {
    /// Spec defaults (NEURONKIT_SPEC § 3.2):
    /// 300_000 / 300_000 / 30d / 7d / 0.25.
    fn default() -> Self {
        Self {
            tick_interval_ms: 300_000,
            audit_check_interval_ms: 300_000,
            decay_window_seconds: 2_592_000.0,
            tombstone_grace_seconds: 604_800.0,
            by_reference_drift_threshold: 0.25,
        }
    }
}
