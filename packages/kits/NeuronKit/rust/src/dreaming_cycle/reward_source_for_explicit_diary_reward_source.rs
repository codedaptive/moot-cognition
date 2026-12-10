// dreaming_cycle/reward_source_for_explicit_diary_reward_source.rs
//
// `RewardSource` for `ExplicitDiaryRewardSource`.

use super::{RecallTraceItem, RewardSourceKind, RewardSource, ExplicitDiaryRewardSource};

impl RewardSource for ExplicitDiaryRewardSource {
    fn kind(&self) -> RewardSourceKind {
        RewardSourceKind::ExplicitDiaryReward
    }

    /// Returns the explicit diary reward when present, otherwise delegates to
    /// `fallback`. Precedence: explicit → fallback (NEURONKIT_SPEC § 3.1
    /// step 1a overrides step 1b when available).
    fn reward(&self, item: &RecallTraceItem) -> f32 {
        if let Some(&explicit) = self.rewards_by_target.get(&item.target) {
            return explicit;
        }
        self.fallback.reward(item)
    }
}
