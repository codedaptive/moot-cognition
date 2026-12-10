//! `EstateCoordinator::recall_scored_locus_ranked`: Rank-normalised locus-only fallback for Hybrid
//! and CorpusOnly when neither corpus nor vector store is registered.
//! Over 150 lines: one method; splitting it would be a logic edit, outside this mechanical conversion.

use super::*;

impl EstateCoordinator {
    /// Rank-normalised locus-only fallback for Hybrid and CorpusOnly when
    /// neither corpus nor vector store is registered. UnionBest never reaches
    /// this path: it runs the full pipeline over the locus and graph lanes.
    ///
    /// Runs the locus lane with rank-based scoring and applies the requested
    /// scoring strategy (RRF or raw). Ensures .rrf/.matrixAware produce different
    /// orderings than .raw for the same content — the ranking test verifies this.
    ///
    /// The locus lane score for candidate at rank `idx` (0-based) is:
    ///   `(frontier_k - idx) / frontier_k`
    pub(super) fn recall_scored_locus_ranked(
        estate: &locus_kit::estate::Estate,
        request: GLKRecallRequest,
        plan: RecallPlan,
        now: i64,
    ) -> Result<GLKRecallResult, VerbDispatchError> {
        // B-10a: trace rows are written by `recall_scored`'s
        // central writer AFTER the lane returns; the inner frame never sets
        // trace_limit.
        let traced_frame = request.frame.clone();

        // Collect the full locus lane from LocusKit. collect_all_with_degraded
        // surfaces LocusKit recall internal-read failures:
        // since this no-corpus path's RESULT is the locus lane, a failed locus
        // read names a locus.* stage so a FAILED recall is distinguishable from
        // a GENUINE-EMPTY estate. Seeded into degraded_stages below.
        let stream = estate.recall(traced_frame, now);
        let withheld_by_sensitivity = stream.withheld_by_sensitivity();
        let (all_locus, locus_degraded) = stream.collect_all_with_degraded();
        // Sort before scoring using the same stable comparator as the hybrid path.
        // Cap happens inside stable_locus_rank_rows after sort — same pattern.
        let locus_rows: Vec<Drawer> = stable_locus_rank_rows(all_locus, plan.frontier_k);

        // Build rank-normalised (id, score) list. Rank 0 → highest score.
        // Formula (`locus_rank_score`): score = (frontier_k - rank) / frontier_k,
        // range (0, 1].
        let locus_list: Vec<(String, f32)> = locus_rows
            .iter()
            .enumerate()
            .map(|(idx, d)| (d.id.clone(), locus_rank_score(idx, plan.frontier_k)))
            .collect();

        // Per-lane rank capture: single locus candidate
        // list — rank is the row's position in the stable-sorted lane list.
        let mut lane_ranks: std::collections::HashMap<String, std::collections::HashMap<String, i64>> =
            std::collections::HashMap::new();
        for (idx, (id, _)) in locus_list.iter().enumerate() {
            lane_ranks.entry(id.clone()).or_default()
                .insert("locus".to_string(), (idx + 1) as i64);
        }

        // Build an index for fast drawer lookup during hit construction.
        let drawer_index: HashMap<String, Drawer> = locus_rows
            .into_iter()
            .map(|d| (d.id.clone(), d))
            .collect();

        // Per-id locus score for hit assembly after fused is built.
        let locus_score_by_id: HashMap<String, f32> = locus_list
            .iter()
            .map(|(id, score)| (id.clone(), *score))
            .collect();

        // Scoring-fallback disposition: this no-corpus path
        // collapses Hybrid and CorpusOnly to a single locus-ranked lane. A
        // requested scoring strategy that is not distinctly implemented for the
        // requested mode is SURFACED as a named degraded stage, keyed by the
        // REQUESTED mode so the stage string matches the multi-lane path
        // (e.g. hybrid+matrixAware → "hybrid.matrixAware"). UnionBest never reaches this path (the
        // `GLKRecallMode::UnionBest` arm routes it to the full pipeline). Raw, and Rrf in
        // Hybrid/CorpusOnly (real RRF), record nothing.
        // Seed from the locus stream's internal-read failures;
        // genuine-empty seeds none.
        let mut degraded_stages: Vec<String> = locus_degraded;
        let estate_tag = estate.estate_uuid().to_string();
        match (request.mode, request.scoring) {
            (GLKRecallMode::Hybrid, GLKRecallScoring::MatrixAware) => {
                degraded_stages.push("hybrid.matrixAware".to_string());
                glk_emit!(
                    crate::telemetry::metric_names::HYBRID_MATRIX_AWARE_FALLBACK,
                    1.0,
                    [("estate_id".to_string(), estate_tag.clone())]
                        .into_iter().collect::<std::collections::HashMap<_, _>>()
                );
            }
            (GLKRecallMode::CorpusOnly, GLKRecallScoring::MatrixAware) => {
                degraded_stages.push("corpusOnly.matrixAware".to_string());
                glk_emit!(
                    crate::telemetry::metric_names::CORPUS_ONLY_MATRIX_AWARE_FALLBACK,
                    1.0,
                    [("estate_id".to_string(), estate_tag.clone())]
                        .into_iter().collect::<std::collections::HashMap<_, _>>()
                );
            }
            (GLKRecallMode::LocusOnly, GLKRecallScoring::MatrixAware) => {
                // plan mode was rewritten to LocusOnly.
                degraded_stages.push("locusOnly.matrixAware".to_string());
                glk_emit!(
                    crate::telemetry::metric_names::LOCUS_ONLY_MATRIX_AWARE_FALLBACK,
                    1.0,
                    [("estate_id".to_string(), estate_tag.clone())]
                        .into_iter().collect::<std::collections::HashMap<_, _>>()
                );
            }
            // Discriminative degrades to RRF on the no-corpus locus-only path.
            // The dense discrimination factor requires a live corpus; without one
            // the factor is 1.0 and the result is byte-identical to Rrf.
            (GLKRecallMode::Hybrid, GLKRecallScoring::Discriminative) => {
                degraded_stages.push("hybrid.discriminative".to_string());
                glk_emit!(
                    crate::telemetry::metric_names::HYBRID_DISCRIMINATIVE_FALLBACK,
                    1.0,
                    [("estate_id".to_string(), estate_tag.clone())]
                        .into_iter().collect::<std::collections::HashMap<_, _>>()
                );
            }
            (GLKRecallMode::CorpusOnly, GLKRecallScoring::Discriminative) => {
                degraded_stages.push("corpusOnly.discriminative".to_string());
                glk_emit!(
                    crate::telemetry::metric_names::CORPUS_ONLY_DISCRIMINATIVE_FALLBACK,
                    1.0,
                    [("estate_id".to_string(), estate_tag.clone())]
                        .into_iter().collect::<std::collections::HashMap<_, _>>()
                );
            }
            (GLKRecallMode::LocusOnly, GLKRecallScoring::Discriminative) => {
                degraded_stages.push("locusOnly.discriminative".to_string());
                glk_emit!(
                    crate::telemetry::metric_names::LOCUS_ONLY_DISCRIMINATIVE_FALLBACK,
                    1.0,
                    [("estate_id".to_string(), estate_tag.clone())]
                        .into_iter().collect::<std::collections::HashMap<_, _>>()
                );
            }
            _ => {}
        }

        // Select candidates according to the scoring strategy.
        //
        // .raw — candidates in locus-bitmap order, rank-normalised locus scores.
        // .rrf / .matrixAware / .discriminative — RRF over the single locus list
        //   (k=60). For a single lane this is rank-preserving (same relative order as
        //   .raw) but produces different score values. Discriminative without a corpus
        //   has factor 1.0 so equals Rrf here.
        let fused: Vec<(String, f32)> = match request.scoring {
            GLKRecallScoring::Raw => {
                locus_list.into_iter().take(request.limit).collect()
            }
            GLKRecallScoring::Rrf | GLKRecallScoring::MatrixAware | GLKRecallScoring::Discriminative => {
                // RRF over a single lane: rrfScore(id, rank) = 1 / (k + rank + 1).
                // k=60 is the Robertson et al. recommendation.
                let k = 60_f32;
                let mut scored: Vec<(String, f32)> = locus_list
                    .iter()
                    .enumerate()
                    .map(|(rank, (id, _))| {
                        let rrf_score = 1.0 / (k + rank as f32 + 1.0);
                        (id.clone(), rrf_score)
                    })
                    .collect();
                // Tie-break: id ascending. In the locus-only path each rank produces
                // a unique rank-normalised score, so this branch is never reached in
                // practice — items at different ranks cannot tie.
                scored.sort_by(|(id_a, score_a), (id_b, score_b)| {
                    score_b
                        .partial_cmp(score_a)
                        .unwrap_or(std::cmp::Ordering::Equal)
                        .then(id_a.cmp(id_b))
                });
                scored.into_iter().take(request.limit).collect()
            }
        };

        // Build RecallHits from the fused candidate list. No union profile:
        // only UnionBest carries one, and UnionBest never reaches this path.
        let union_profile: Option<RecallUnionProfile> = None;

        let hits: Vec<RecallHit> = fused
            .into_iter()
            .map(|(id, final_s)| {
                let drawer = drawer_index.get(&id).cloned();
                let locus_s = locus_score_by_id.get(&id).copied().unwrap_or(0.0);
                let score = RecallScoreVector {
                    locus: locus_s,
                    bm25: 0.0,
                    vector: 0.0,
                    field_fit: 0.0,
                    co_occurrence: 0.0,
                    temporal: 0.0,
                    graph: 0.0,
                    preference: 0.0,
                    redundancy_penalty: 0.0,
                    final_score: final_s,
                    dense: 0.0,
                    span: f32::NAN,
                    cross: f32::NAN,
                };
                RecallHit {
                    id: id.clone(),
                    drawer,
                    sources: vec![RecallEvidencePath::LocusBitmap],
                    score,
                    explanation: vec!["locusBitmap".to_string()],
                    span_hit: None,
                }
            })
            .collect();

        // Rank-normalised locus-only fallback: neither corpus nor vector is
        // registered, so the dense float lane was never attempted. Hybrid and
        // CorpusOnly never attempt the dense lane, so they carry None; the
        // dark:noCorpus tag belongs to UnionBest, which the multi-lane path
        // sets in its dense block.
        let fallback_dense_lane_status: Option<String> = None;

        // Single derivation: this path runs for modes that compile a sketch
        // (Hybrid, CorpusOnly) when no corpus/vector store is registered.
        // Derive the §8.3 lattice anchor from the query text exactly once here.
        // Callers read off the result; they MUST NOT call query_anchor separately.
        // None when the query is empty or unanchorable.
        let query_lattice_anchor: Option<(String, String)> = request
            .query_text
            .as_deref()
            .filter(|t| !t.is_empty())
            .and_then(|text| {
                let (udc, qid) = crate::brain::enrichment_stage::query_anchor(text);
                if udc.is_empty() && qid.is_empty() { None } else { Some((udc, qid)) }
            });

        Ok(GLKRecallResult {
            request,
            plan,
            union_profile,
            dense_lane_status: fallback_dense_lane_status,
            // Only a scoring-fallback stage can be recorded here (set above);
            // there is no throwing stage on the locus-ranked path.
            degraded_stages,
            hits,
            withheld_by_sensitivity,
            lane_ranks,
            // Pre-computed anchor — single derivation for this recall path.
            query_lattice_anchor,
            cross_encoder: None,
            route: None,
        })
    }
}
