// estate_maintenance_reader/age_seconds_since.rs
//
// The `age_seconds_since` function.

// ── Scan builder ─────────────────────────────────────────────────────

/// Age in seconds of a store timestamp against the caller's `now`.
///
/// Unit boundary: `now` is epoch-SECONDS (the governor passes
/// `now_epoch_secs as i64`), while the store stamps `Drawer::filed_at` and
/// `Drawer::tombstoned_at` in epoch-MILLISECONDS. `now` is widened to
/// milliseconds so the subtraction is in one unit and the sub-second part of
/// the store timestamp survives (Swift's `Date.timeIntervalSince` keeps it
/// too). The result is in seconds, clamped at 0 for a timestamp after `now`.
/// `saturating_mul` keeps an out-of-range `now` from wrapping.
pub(super) fn age_seconds_since(now_secs: i64, stored_epoch_ms: i64) -> f64 {
    (now_secs.saturating_mul(1000) - stored_epoch_ms).max(0) as f64 / 1000.0
}
