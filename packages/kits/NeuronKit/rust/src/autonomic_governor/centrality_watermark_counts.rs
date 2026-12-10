// autonomic_governor/centrality_watermark_counts.rs
//
// The `centrality_watermark_counts` function.

use std::sync::Mutex;

use genius_locus_kit::{EstateCoordinator, EstateHandle};

/// The graph-centrality producer's watermark for the estate `handle`
/// addresses: (live drawers, tunnels, KG facts), read through GLK
/// `all_drawers`, `all_tunnels` and `recall_kg_facts` under one coordinator
/// lock. The lock is released before returning, so the producer duty that
/// follows can lock it.
///
/// # Errors
/// A poisoned coordinator lock, or the first GLK read's error (a quiesced or
/// draining estate among them), as text.
pub(super) fn centrality_watermark_counts(
    coord: &Mutex<EstateCoordinator>,
    handle: &EstateHandle,
) -> Result<(usize, usize, usize), String> {
    let guard = coord.lock().map_err(|e| format!("coordinator lock poisoned: {e}"))?;
    let drawers = guard.all_drawers(handle).map_err(|e| format!("all_drawers: {e:?}"))?;
    let tunnels = guard.all_tunnels(handle).map_err(|e| format!("all_tunnels: {e:?}"))?;
    let facts = guard.recall_kg_facts(handle).map_err(|e| format!("recall_kg_facts: {e:?}"))?;
    Ok((
        drawers.iter().filter(|d| d.tombstoned_at.is_none()).count(),
        tunnels.len(),
        facts.len(),
    ))
}
