// room_topics/cohort.rs — the EstateCoordinator reads that admit a room's topic
// cohort and resolve its source text.

use super::RoomTopicCandidate;
use crate::signal_read::SignalReadError;
use crate::{EstateCoordinator, EstateHandle};
use corpus_kit_providers::room_topic_store::RoomTopicDocument;
use uuid::Uuid;

impl EstateCoordinator {
    pub(crate) fn room_topic_cohort(&self, handle: &EstateHandle, room_id: &str, max_documents: usize)
        -> Result<Vec<RoomTopicDocument>, SignalReadError> {
        let eligible = self.room_topic_eligible(handle, room_id, max_documents)?;
        self.room_topic_documents(handle, eligible)
    }
    /// The room's admitted drawers from the drawer rows alone, before any
    /// source text is read: callers that only need the size can stop here.
    pub(crate) fn room_topic_eligible(&self, handle: &EstateHandle, room_id: &str, max_documents: usize)
        -> Result<Vec<RoomTopicCandidate>, SignalReadError> {
        let estate = self.estate_for(handle).map_err(|e| SignalReadError::Underlying(format!("{e:?}")))?;
        let room_uuid = Uuid::parse_str(room_id).map_err(|e| SignalReadError::Underlying(e.to_string()))?;
        let nodes = estate.node_store().ok_or_else(|| SignalReadError::Underlying("no node store".into()))?;
        let room = nodes.get_node(room_uuid).map_err(|e| SignalReadError::Underlying(format!("{e:?}")))?
            .filter(|n| n.depth == 2 && n.tombstoned_hlc.is_none())
            .ok_or_else(|| SignalReadError::Underlying("invalid room ID".into()))?;
        // The room's own drawers (the room and every chest under it) in one
        // indexed query, never a page walk of the whole estate per room. Drawers
        // parented at the room itself stay out; sorted by id so the membership
        // revision is the walk's digest; one document past the budget is kept
        // so an over-budget room still reads as over budget.
        let wing_id = room.parent_id.ok_or_else(|| SignalReadError::Underlying("room without a wing".into()))?;
        let wing = nodes.get_node(wing_id).map_err(|e| SignalReadError::Underlying(format!("{e:?}")))?
            .ok_or_else(|| SignalReadError::Underlying("room without a wing".into()))?;
        let mut drawers = estate.drawers_in_wing_room(&wing.display_name, &room.display_name)
            .map_err(|e| SignalReadError::Underlying(format!("{e:?}")))?;
        drawers.sort_by(|a, b| a.id.cmp(&b.id));
        let room_key = room.id.to_string().to_lowercase();
        let mut eligible = Vec::new();
        for drawer in &drawers {
            let state = drawer.adjective_bitmap & 0x3f;
            let tier = (drawer.adjective_bitmap >> 6) & 0x3f;
            if state > 3 || (tier != 0 && tier != 16) || drawer.tombstoned_at.is_some() { continue; }
            let Ok(chest_uuid) = Uuid::parse_str(&drawer.parent_node_id) else { continue; };
            let chest_key = chest_uuid.to_string().to_lowercase();
            if chest_key == room_key { continue; }
            eligible.push(RoomTopicCandidate { id: drawer.id.clone(), chest_id: chest_key, state, tier });
            if eligible.len() > max_documents { break; }
        }
        Ok(eligible)
    }
    /// Resolve the candidates' source text; a candidate with no source record
    /// is left out.
    pub(crate) fn room_topic_documents(&self, handle: &EstateHandle, eligible: Vec<RoomTopicCandidate>)
        -> Result<Vec<RoomTopicDocument>, SignalReadError> {
        let corpus = self.corpus_for(handle).ok_or_else(|| SignalReadError::Underlying("no corpus".into()))?;
        let (_, _, source) = corpus.scoped_lsa_resources();
        let ids: Vec<&str> = eligible.iter().map(|r| r.id.as_str()).collect();
        let records = source.records_for(&ids).map_err(|e| SignalReadError::Underlying(format!("{e:?}")))?;
        let mut out = Vec::new();
        for candidate in eligible {
            if let Some(record) = records.get(&candidate.id) {
                out.push(RoomTopicDocument { id: record.id.clone(), chest_id: candidate.chest_id,
                    revision: record.revision, digest: record.digest.clone(),
                    text: record.effective_dense_text().into(), raw_state: candidate.state,
                    raw_sensitivity: candidate.tier });
            }
        }
        Ok(out)
    }
}
