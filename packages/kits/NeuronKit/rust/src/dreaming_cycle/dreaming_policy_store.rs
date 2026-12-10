// dreaming_cycle/dreaming_policy_store.rs
//
// The `DreamingPolicyStore` trait.

use crate::solver_bandit::SolverBandit;

use super::{DreamingPolicy, DreamingDaemonState};

/// Persistence seam for the dreaming policy ("substrate-resident in
/// manifest", NEURONKIT_SPEC § 3.1).
///
/// The daemon never touches the manifest directly (B-1). It loads and
/// saves the policy through this trait. The production adapter
/// `EstateManifestDreamingPolicyStore` binds these methods to the estate
/// manifest via the GLK estate verb surface. Tests satisfy the seam with
/// an in-memory store.
pub trait DreamingPolicyStore {
    /// Load the persisted policy, or `None` if none has been saved (the
    /// daemon then falls back to `DreamingPolicy::default()`).
    fn load_policy(&self) -> Option<DreamingPolicy>;

    /// Persist the policy. Subsequent `load_policy()` calls return it.
    fn save_policy(&mut self, policy: DreamingPolicy);

    /// Load the persisted Thompson-Sampling bandit, or `None` if none has been
    /// saved (the daemon then starts from a fresh uniform-prior bandit). Loaded
    /// once at governor construction so a restart resumes the learned trigger-mode
    /// posterior (NEURONKIT_SPEC § 3.4). Default: no bandit persisted.
    fn load_bandit(&self) -> Option<SolverBandit> {
        None
    }

    /// Persist the bandit state. The governor calls this after each cycle.
    /// Default: discard (in-memory only); the manifest-backed store overrides it.
    fn save_bandit(&mut self, _bandit: SolverBandit) {}

    /// Load the persisted daemon cycle state, or `None` if none has been saved
    /// (the daemon then starts from its defaults). Loaded once at governor
    /// construction so a restart continues from the prior run's idempotency/cycle
    /// memory. Default: no state persisted.
    fn load_daemon_state(&self) -> Option<DreamingDaemonState> {
        None
    }

    /// Persist the daemon cycle state. The governor calls this after a tick in
    /// which the state changed. Default: discard (in-memory only); the
    /// manifest-backed store overrides it.
    fn save_daemon_state(&mut self, _state: DreamingDaemonState) {}
}
