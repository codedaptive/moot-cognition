// brain/span_encode_duty/encode_batch_with.rs — one span-encode drain batch.
// Over 150 lines: `encode_batch_with` is one 144-line function, and cutting it
// needs a logic edit.
use corpus_kit::encoder::SpanEncoder;
use synapsekit::vector_store::SpanVectorWrite;
use crate::span_content_version::span_content_version;
use crate::span_encoder_lane_fault::is_lane_fatal;

use super::span_inputs::span_inputs;
use super::span_plan::span_plan;
use super::{SpanEncodeBatchResult, SpanEncodeContext, SpanVectorWriter};

// MARK: - Core duty

/// Process one span-encode drain batch.
///
/// - Encoder `None` → skip (no rows written, bits stay clear).
/// - Per-drawer failure → non-fatal; `failed` count incremented, bit 27 stays clear.
/// - Lane-fatal encode error (`DeadlineExceeded`, `ModelDead`) → encoding
///   stops (a watched encoder has turned its lane off): from the batch call,
///   no drawer's own call is made, every drawer stays owed and none is
///   counted failed; from a drawer's own call, that drawer is counted failed
///   and the drawers after it stay owed.
pub fn encode_batch_with(
    context: &dyn SpanEncodeContext,
    encoder: Option<&dyn SpanEncoder>,
    writer: &dyn SpanVectorWriter,
    limit: usize,
) -> Result<SpanEncodeBatchResult, String> {
    let encoder = match encoder {
        Some(e) => e,
        None => {
            // No encoder: return an empty result and write nothing; bits stay clear.
            // (No OSLog in Rust; callers log if needed.)
            return Ok(SpanEncodeBatchResult::default());
        }
    };

    let pending = context.pending_span_encode_batch(limit)?;
    if pending.is_empty() {
        return Ok(SpanEncodeBatchResult::default());
    }

    let spec = encoder.spec();
    let mut encoded_source_ids = Vec::new();
    let mut encoded = 0usize;
    let mut skipped = 0usize;
    let mut failed = 0usize;

    // ADR-028 E1: the encoder sees the batch once. Every drawer's spans are
    // planned first and their texts laid end to end in drawer order; one
    // `encode_spans` call covers them all (the encoder batches the list
    // itself) and the vectors are dealt back to each drawer by its range.
    // Results match one call per drawer; only the number of round trips differs.
    struct Plan<'a> {
        drawer_id: &'a str,
        content: &'a str,
        bounds: Vec<(usize, usize)>,
        range: std::ops::Range<usize>,
    }
    let mut plans: Vec<Plan<'_>> = Vec::new();
    let mut all_texts: Vec<String> = Vec::new();
    for (drawer_id, content) in &pending {
        let plan = if content.is_empty() { None } else { span_plan(content, spec) };
        let Some((bounds, texts)) = plan else {
            skipped += 1;
            continue;
        };
        let start = all_texts.len();
        all_texts.extend(texts);
        plans.push(Plan { drawer_id, content, bounds, range: start..all_texts.len() });
    }

    // One batch call. When the batch as a whole fails, every drawer is
    // encoded on its own below, so one bad drawer costs itself, not the
    // batch; when it fails lane-fatal, no drawer is encoded.
    let batch_vectors: Option<Vec<Vec<f32>>> = if all_texts.is_empty() {
        None
    } else {
        let refs: Vec<&str> = all_texts.iter().map(String::as_str).collect();
        match encoder.encode_spans(&refs) {
            Ok(vectors) if vectors.len() == all_texts.len() => Some(vectors),
            Err(error) if is_lane_fatal(&error) => {
                plans.clear();
                None
            }
            _ => None,
        }
    };

    // One publication for the batch: every span write below lands in the
    // store's deferred window and `end_batch` publishes once after the loop.
    // The loop never returns early (a drawer's failure is counted and the
    // next drawer runs, or the loop ends on a lane-fatal error), so the
    // publish is reached on every path.
    writer.begin_batch().map_err(|e| format!("span encode: begin batch: {e}"))?;
    // The drawers' span sets, rechecked for liveness and written together after the loop.
    let mut staged: Vec<SpanVectorWrite> = Vec::new();
    let mut staged_content: Vec<&str> = Vec::new();
    for plan in &plans {
        let drawer_id = plan.drawer_id;
        let content = plan.content;
        let vectors: Vec<Vec<f32>> = match &batch_vectors {
            Some(vectors) => vectors[plan.range.clone()].to_vec(),
            None => {
                let refs: Vec<&str> =
                    all_texts[plan.range.clone()].iter().map(String::as_str).collect();
                match encoder.encode_spans(&refs) {
                    Ok(vectors) if vectors.len() == plan.bounds.len() => vectors,
                    Err(error) if is_lane_fatal(&error) => {
                        failed += 1;
                        break;
                    }
                    _ => {
                        failed += 1;
                        continue;
                    }
                }
            }
        };
        let inputs = span_inputs(content, &plan.bounds, &vectors);
        staged.push(SpanVectorWrite { item_id: drawer_id.to_string(), model_id: spec.model_id.clone(),
            model_version: spec.model_version.clone(), spans: inputs });
        staged_content.push(content);
    }

    // SECURITY: liveness recheck (destruction contract), every staged drawer, after all encoding
    // and immediately before the write. The pending snapshot was read before the drawers were
    // encoded; an erase or a content write that landed in between must not be undone by a span
    // write that recreates content-derived rows for a tombstoned drawer, or stamps spans of the
    // old text with a content version the drawer no longer has. Skip when the drawer is gone or
    // tombstoned, or when its current content no longer hashes to the version stamped on the
    // spans; bit 27 stays clear, so a rewritten drawer is re-encoded on the next pump from its
    // current content.
    let mut live = Vec::new();
    for (write, content) in staged.into_iter().zip(staged_content) {
        match context.live_span_encode_content(&write.item_id) {
            Ok(Some(live_content)) if span_content_version(&live_content) == span_content_version(content) => live.push(write),
            Ok(_) => skipped += 1,
            Err(_) => failed += 1,
        }
    }

    // Every live drawer's span rows in one transaction. When that write fails as a whole (it is
    // all or nothing), each drawer is written on its own, so one bad drawer costs itself, not the
    // batch.
    let written: Vec<&SpanVectorWrite> = if writer.write_span_vectors_batch(&live).is_ok() {
        live.iter().collect()
    } else {
        live.iter().filter(|write| {
            let ok = writer.write_span_vectors_batch(std::slice::from_ref(*write)).is_ok();
            if !ok { failed += 1; }
            ok
        }).collect()
    };
    // Bit 27 only for drawers whose rows are written.
    for write in written {
        match context.set_span_indexed(&write.item_id, true) {
            Ok(()) => { encoded += 1; encoded_source_ids.push(write.item_id.clone()); }
            Err(_) => failed += 1,
        }
    }

    writer.end_batch().map_err(|e| format!("span encode: end batch: {e}"))?;

    Ok(SpanEncodeBatchResult { encoded, skipped, failed, encoded_source_ids })
}
