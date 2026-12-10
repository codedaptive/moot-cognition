// centroid_arctic/container_cohorts.rs — today's live Arctic cohort of every container.

use std::collections::{HashMap, HashSet};

use uuid::Uuid;

use crate::signal_read::{SignalReadError, SignalScope};
use crate::span_content_version::span_content_version;
use crate::{EstateCoordinator, EstateHandle};
use super::checkpoint_keys::ARCTIC_REVISION_LABEL;
use super::container_cohort::ContainerCohort;

impl EstateCoordinator {
    pub(super) fn container_cohorts(&self, handle: &EstateHandle, model_id: &str,
                         max_sources: usize, scope: &SignalScope) -> Result<HashMap<String, ContainerCohort>, SignalReadError> {
        let estate = self.estate_for(handle).map_err(|e| SignalReadError::Underlying(format!("{e:?}")))?;
        let vectors = self.vector_store_for(handle).ok_or_else(||
            SignalReadError::Underlying("no vector store".into()))?;
        let nodes = estate.node_store().ok_or_else(||
            SignalReadError::Underlying("no node store".into()))?;
        let selected_nodes = self.centroid_scope_nodes(handle, scope)?;
        let mut cursor: Option<String> = None;
        let mut count = 0;
        let mut sums: HashMap<String, (Vec<f32>, usize, Vec<String>)> = HashMap::new();
        // Today's Arctic tokens per container, `"<id>:<parent>:<content version>:<spans>"`,
        // the same strings the fold digests into `LaneCentroidCheckpoint::arctic`.
        let mut identities: HashMap<String, corpus_kit::SourceSetDigest> = HashMap::new();
        let live = self.live_content_filter(handle);
        loop {
            let page = estate.active_drawers_after(cursor.as_deref(), 256)
                .map_err(|e| SignalReadError::Underlying(format!("{e:?}")))?;
            if page.is_empty() { break; }
            cursor = page.last().map(|row| row.id.clone());
            let mut eligible: Vec<_> = page.iter().filter(|row| {
                let tier = (row.adjective_bitmap >> 6) & 0x3f;
                (row.adjective_bitmap & 0x3f) <= 3 && (tier == 0 || tier == 16)
                    && row.tombstoned_at.is_none()
                    && selected_nodes.as_ref().map_or(true, |ids| ids.contains(&row.parent_node_id.to_lowercase()))
            }).collect();
            // CorpusKit-tombstoned drawers leave the cohort before it is counted or read, so the
            // source budget and the revision cover live members only. update_lane_centroids drops
            // the same drawers from its eligible set, so the fold and this cohort name the same members.
            let page_ids: HashSet<String> = eligible.iter().map(|row| row.id.clone()).collect();
            let removed = live.removed_among(&page_ids).map_err(|e| SignalReadError::Underlying(format!("{e:?}")))?;
            eligible.retain(|row| !removed.contains(&row.id));
            count += eligible.len();
            if count > max_sources { return Err(SignalReadError::Underlying("container source budget".into())); }
            let ids: Vec<_> = eligible.iter().map(|row| row.id.as_str()).collect();
            let span_rows = vectors.span_vectors(&ids, model_id)
                .map_err(|e| SignalReadError::Underlying(format!("{e:?}")))?;
            for row in eligible {
                let current_version = span_content_version(&row.content);
                let live: Vec<_> = span_rows.get(&row.id).into_iter().flatten()
                    .filter(|span| span.content_version == current_version).collect();
                if live.is_empty() { continue; }
                let mut parent = Uuid::parse_str(&row.parent_node_id).ok();
                while let Some(node_id) = parent {
                    let Some(node) = nodes.get_node(node_id)
                        .map_err(|e| SignalReadError::Underlying(format!("{e:?}")))? else { break; };
                    if node.lifecycle != 0 { break; }
                    let key = node.id.to_string().to_lowercase();
                    if selected_nodes.as_ref().is_some_and(|ids| !ids.contains(&key)) { parent = node.parent_id; continue; }
                    let entry = sums.entry(key.clone()).or_default();
                    entry.2.push(row.id.clone());
                    for span in &live {
                        if entry.0.is_empty() { entry.0.resize(span.int8.len(), 0.0); }
                        if entry.0.len() != span.int8.len() {
                            return Err(SignalReadError::Underlying("incompatible span dimensions".into()));
                        }
                        for (target, value) in entry.0.iter_mut().zip(&span.int8) {
                            *target += *value as f32 * span.scale;
                        }
                        entry.1 += 1;
                    }
                    identities.entry(key).or_default().insert(&format!("{}:{}:{}:{}",
                        row.id, row.parent_node_id, current_version, live.len()));
                    parent = node.parent_id;
                }
            }
            if page.len() < 256 { break; }
        }
        let mut result = HashMap::new();
        for (node_id, (sum, span_count, mut source_ids)) in sums {
            source_ids.sort();
            let revision = identities.remove(&node_id).unwrap_or_default().revision(ARCTIC_REVISION_LABEL);
            result.insert(node_id, ContainerCohort { sum, span_count, source_ids, revision });
        }
        Ok(result)
    }
}
