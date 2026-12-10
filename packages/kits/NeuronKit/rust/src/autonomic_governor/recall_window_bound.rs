// autonomic_governor/recall_window_bound.rs
//
// The `recall_window_bound` function.

/// A recall-trace window bound: the instant `epoch_secs` (fractional) floored
/// to its millisecond, in the millisecond form `recall_trace.recalledAt` is
/// stored and compared in (LOCUSKIT_SPEC I-7). A whole-second bound would drop
/// the traces recalled earlier in the same second when used as an upper bound.
pub(super) fn recall_window_bound(epoch_secs: f64) -> String {
    genius_locus_kit::format_iso8601((epoch_secs * 1000.0).floor() as i64)
}
