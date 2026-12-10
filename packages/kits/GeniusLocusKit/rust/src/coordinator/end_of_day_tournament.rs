//! `EstateCoordinator::end_of_day_tournament`: Folds the day's recalls into per-drawer
//! Bradley-Terry ratings: every recall trace since `now - 24h` is grouped by minute of
//! `recalled_at`; within a group the first-listed drawer beats the others (one observation per
//! group with two or more targets); the observations feed an estimator seeded from the stored
//! ratings; the resulting strengths are upserted into `recall_ratings`.

use super::*;

impl EstateCoordinator {
    // MARK: - end_of_day_tournament

    /// Folds the day's recalls into per-drawer Bradley-Terry ratings: every
    /// recall trace since `now - 24h` is grouped by minute of `recalled_at`;
    /// within a group the first-listed drawer beats the others (one
    /// observation per group with two or more targets); the observations
    /// feed an estimator seeded from the stored ratings; the resulting
    /// strengths are upserted into `recall_ratings`. Drawer ids that are not
    /// UUID strings are skipped; a drawer's stored `contests` count is
    /// carried forward and incremented by the observations it took part in.
    /// `now_millis` is the caller's clock in epoch milliseconds; nothing
    /// reads the wall clock.
    pub fn end_of_day_tournament(
        &self,
        handle: &EstateHandle,
        now_millis: i64,
    ) -> Result<crate::brain::end_of_day_tournament::TournamentReport, VerbDispatchError> {
        use crate::brain::end_of_day_tournament::{
            fold_ratings, group_contests, TournamentReport, TOURNAMENT_WINDOW_SECONDS,
        };
        let estate = self.estate_for_verb(handle)?;
        // The trace window reads are ISO8601 bounds in the millisecond form
        // the trace rows carry (`format_iso8601`, clamped to 0001..9999), at
        // `now`'s full millisecond: a bound floored
        // to the second would drop, as the upper edge, the traces recalled
        // earlier in that second. `now_iso` is also the rating clock.
        let now_iso = persistence_kit::timestamp::format_iso8601(now_millis);
        let since_iso = persistence_kit::timestamp::format_iso8601(
            now_millis.saturating_sub(TOURNAMENT_WINDOW_SECONDS.saturating_mul(1000)));
        let traces = estate
            .recent_recall_traces(&since_iso, &now_iso)
            .map_err(|e| remap("end_of_day_tournament", "", e))?;

        let contests = group_contests(&traces);
        if contests.observations.is_empty() {
            return Ok(TournamentReport { contests: 0, rated_drawers: 0 });
        }

        let participant_ids: Vec<String> =
            contests.appearances.keys().map(|id| id.to_string()).collect();
        let id_refs: Vec<&str> = participant_ids.iter().map(String::as_str).collect();
        let stored = estate
            .recall_ratings(&id_refs)
            .map_err(|e| remap("end_of_day_tournament", "", e))?;
        let ratings = fold_ratings(&contests, &stored, &now_iso);
        estate
            .upsert_recall_ratings(&ratings)
            .map_err(|e| remap("end_of_day_tournament", "", e))?;
        Ok(TournamentReport {
            contests: contests.observations.len(),
            rated_drawers: ratings.len(),
        })
    }
}
