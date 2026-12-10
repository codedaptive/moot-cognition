// dreaming_cycle/prune_cutoff_iso.rs
//
// The `prune_cutoff_iso` function.

/// Format epoch seconds as the canonical recall-trace ISO8601 string
/// (`YYYY-MM-DDTHH:MM:SS.000Z`), matching LocusKit's `recalledAt` storage
/// format so a lexicographic `recalledAt < cutoff` comparison is exact. The
/// fractional part is always `.000` (the trace clock is epoch-seconds).
pub(super) fn prune_cutoff_iso(epoch_secs: i64) -> String {
    // The dreaming daemon works internally in epoch-SECONDS (its cadence and
    // retention windows are tuned in seconds). `topology_analysis::epoch_to_iso8601`
    // consumes epoch-MILLISECONDS, so convert at this boundary. It emits
    // `...SSZ` (no fraction); splice in `.000` before the trailing `Z` to match the
    // recalledAt format (the ~30-day cutoff is days from any trace, so the
    // fractional part never affects the lexicographic comparison).
    let no_frac = crate::topology_analysis::epoch_to_iso8601(epoch_secs * 1000);
    match no_frac.strip_suffix('Z') {
        Some(prefix) => format!("{prefix}.000Z"),
        None => no_frac, // defensive: formatter always ends in Z
    }
}
