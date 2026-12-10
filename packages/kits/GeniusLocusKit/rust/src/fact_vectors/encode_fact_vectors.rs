// fact_vectors/encode_fact_vectors.rs — encodes and writes a batch of facts' halves.

use corpus_kit::encoder::SpanEncoder;
use locus_kit::kg_fact::KGFact;
use synapsekit::VectorStore;

use crate::coordinator::{EstateCoordinator, GeniusLocusKitError};
use crate::handle::EstateHandle;
use super::fact_vector_texts;
use super::fact_vector_inputs::fact_vector_inputs;

impl EstateCoordinator {
    /// Encode `facts`' halves and write their rows, setting bit 14 on each
    /// fact written. Both halves of every fact go to the encoder in ONE
    /// `encode_spans` call (ADR-028 E1, as the drawer batch); when that call
    /// fails or returns the wrong count, each fact is encoded on its own so
    /// one bad fact costs itself, not the batch. A lane-fatal encode error
    /// (`DeadlineExceeded`, `ModelDead`) stops the batch instead (a watched
    /// encoder has turned its lane off): the facts not yet written stay owed
    /// and are not counted failed. Returns `(encoded, failed)`.
    ///
    /// A fact retired between the debt read and the write (through the
    /// LocusKit store, from another thread) still gets its rows and its bit,
    /// and each written fact is then re-read
    /// (`reclaim_if_retired_after_write`): a fact retired by then has the
    /// rows just written deleted here.
    pub(crate) fn encode_fact_vectors(
        &self,
        handle: &EstateHandle,
        facts: &[KGFact],
        encoder: &dyn SpanEncoder,
        store: &VectorStore,
        now: i64,
    ) -> Result<(usize, usize), GeniusLocusKitError> {
        if facts.is_empty() {
            return Ok((0, 0));
        }
        let estate = self.estate_for(handle)?;
        let spec = encoder.spec();
        let all_texts: Vec<String> = facts.iter().flat_map(fact_vector_texts).collect();
        let refs: Vec<&str> = all_texts.iter().map(String::as_str).collect();
        let batch_vectors: Option<Vec<Vec<f32>>> = match encoder.encode_spans(&refs) {
            Ok(vectors) if vectors.len() == all_texts.len() => Some(vectors),
            Ok(vectors) => {
                eprintln!(
                    "[glk] factVectors: batch encoder returned {} vectors for {} halves — encoding per fact",
                    vectors.len(),
                    all_texts.len()
                );
                None
            }
            Err(error) if crate::span_encoder_lane_fault::is_lane_fatal(&error) => {
                eprintln!("[glk] factVectors: batch encode failed ({error:?}) — lane off, facts left owed");
                return Ok((0, 0));
            }
            Err(error) => {
                eprintln!("[glk] factVectors: batch encode failed ({error:?}) — encoding per fact");
                None
            }
        };

        let (mut encoded, mut failed) = (0usize, 0usize);
        for (offset, fact) in facts.iter().enumerate() {
            let vectors: Result<Vec<Vec<f32>>, String> = match &batch_vectors {
                Some(vectors) => Ok(vectors[offset * 2..offset * 2 + 2].to_vec()),
                None => {
                    let texts = fact_vector_texts(fact);
                    let halves: Vec<&str> = texts.iter().map(String::as_str).collect();
                    match encoder.encode_spans(&halves) {
                        Ok(vectors) if vectors.len() == 2 => Ok(vectors),
                        Ok(vectors) => Err(format!(
                            "encoder returned {} vectors for the 2 halves of fact {}",
                            vectors.len(),
                            fact.id
                        )),
                        Err(error) if crate::span_encoder_lane_fault::is_lane_fatal(&error) => break,
                        Err(error) => Err(format!("{error:?}")),
                    }
                }
            };
            let written = vectors.and_then(|vectors| {
                store
                    .write_span_vectors(
                        &fact.id,
                        &spec.model_id,
                        &spec.model_version,
                        &fact_vector_inputs(fact, &vectors),
                        now,
                    )
                    .map_err(|e| format!("{e:?}"))?;
                estate.set_fact_vectors_indexed(&fact.id, true).map_err(|e| format!("{e:?}"))
            });
            match written {
                Ok(_) => {
                    encoded += 1;
                    self.reclaim_if_retired_after_write(handle, store, &fact.id);
                }
                Err(error) => {
                    failed += 1;
                    eprintln!("[glk] factVectors: fact={} error: {error}", fact.id);
                }
            }
        }
        Ok((encoded, failed))
    }
}
