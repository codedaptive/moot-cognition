// dreaming_cycle/default_for_dreaming_policy.rs
//
// `Default` for `DreamingPolicy`.

use super::{DreamingPolicy, DEFAULT_BETA_PRUNE_WINDOW_SECS};

impl Default for DreamingPolicy {
    /// Spec defaults (NEURONKIT_SPEC § 3.1): 0.6 / 0.7 / 3 / 30_000 / 1, and
    /// the 14-day BETA prune window (S-623).
    fn default() -> Self {
        Self {
            min_success_rate: 0.6,
            min_confidence: 0.7,
            min_attempts: 3,
            tick_interval_ms: 30_000,
            event_observation_threshold: 1,
            beta_prune_window_secs: DEFAULT_BETA_PRUNE_WINDOW_SECS,
        }
    }
}
