// intake/write_ssc_facts.rs — computes and stores one drawer's SSC facts.

use locus_kit::estate::Estate;

/// Compute and store one drawer's SSC facts — `enrichment_stage::facts`, the
/// bare grammar-v1 pair list (e.g. "entity: louvre, place: paris") that
/// `ssc_facts::lexical_supplement` tokenises into the BM25 document
/// (contract sheet §6). Runs after every content write and before that
/// content is indexed; `None` when no noun anchors. Empty content writes
/// nothing. Best-effort: the drawer row is already durable, so a failed
/// facts write is reported on stderr rather than failing the capture.
pub(crate) fn write_ssc_facts(estate: &Estate, drawer: &locus_kit::drawer::Drawer) {
    if drawer.content.is_empty() {
        return;
    }
    let facts = crate::brain::enrichment_stage::facts(&drawer.content);
    if let Err(e) = estate.set_ssc_facts(&drawer.id, facts.as_deref()) {
        eprintln!("[glk] ssc_facts write failed for drawer {}: {e:?}", drawer.id);
    }
}
