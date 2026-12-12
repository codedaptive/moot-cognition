// intake/backfill_ssc_facts.rs — the one-time SSC facts backfill over drawers
// whose facts column is NULL.

use super::verb_fail::verb_fail;
use crate::coordinator::{EstateCoordinator, VerbDispatchError};
use crate::handle::EstateHandle;

impl EstateCoordinator {
    /// Write SSC facts for every active drawer whose `ssc_facts` column is
    /// NULL and whose content anchors at least one fact — the one-time
    /// backfill `mootx01 upgrade` runs on an estate whose drawers predate the
    /// column (contract sheet §6). The capture path writes a drawer's facts
    /// before the drawer is encoded, so a live estate never accrues facts
    /// debt; a migrated estate arrives with every row NULL.
    ///
    /// Rows whose content yields no facts stay NULL and are not counted, so a
    /// second pass over the same estate writes nothing: the returned count is
    /// exactly the number of rows whose BM25 document changed, which is the
    /// caller's signal to rebuild the index (`reindex_corpus`). The facts are
    /// a pure function of content and are computed with a bounded fan-out per
    /// page; the writes are per-row updates.
    ///
    /// `now_ms` is the instant (epoch milliseconds) every facts write in the
    /// pass is stamped with.
    pub fn backfill_ssc_facts(&self, handle: &EstateHandle, now_ms: i64) -> Result<usize, VerbDispatchError> {
        // A recall's cached fetch never outlives this write.
        self.bump_recall_generation(handle);
        let estate = self.estate_for_verb(handle)?;
        let cap = std::thread::available_parallelism().map(|n| n.get()).unwrap_or(1);
        let page_size = 2_000usize;
        let mut written = 0usize;
        let mut cursor: Option<String> = None;
        loop {
            let page = estate
                .active_drawers_after(cursor.as_deref(), page_size)
                .map_err(|e| verb_fail(format!("backfill_ssc_facts: active_drawers_after failed: {e:?}")))?;
            if page.is_empty() {
                break;
            }
            cursor = page.last().map(|d| d.id.clone());
            let owing: Vec<&locus_kit::drawer::Drawer> = page
                .iter()
                .filter(|d| d.ssc_facts.is_none() && !d.content.is_empty())
                .collect();
            for chunk in owing.chunks(cap) {
                let facts: Vec<Option<String>> = std::thread::scope(|scope| {
                    let handles: Vec<_> = chunk
                        .iter()
                        .map(|d| scope.spawn(|| crate::brain::enrichment_stage::facts(&d.content)))
                        .collect();
                    handles.into_iter().map(|h| h.join().expect("facts worker")).collect()
                });
                for (drawer, value) in chunk.iter().zip(facts.iter()) {
                    let Some(value) = value.as_deref() else { continue };
                    estate
                        .set_ssc_facts_at(&drawer.id, Some(value), now_ms)
                        .map_err(|e| verb_fail(format!("backfill_ssc_facts: set_ssc_facts_at failed for {}: {e:?}", drawer.id)))?;
                    written += 1;
                }
            }
            if page.len() < page_size {
                break;
            }
        }
        Ok(written)
    }
}
