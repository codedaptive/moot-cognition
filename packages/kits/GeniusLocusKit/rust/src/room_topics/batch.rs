// room_topics/batch.rs — the EstateCoordinator room-topics duty: the owed-room
// census read and the bounded build batch.

use crate::signal_read::SignalReadError;
use crate::{EstateCoordinator, EstateHandle};
use crate::brain::duty_queue::DutyKind;
use corpus_kit_providers::room_topic_store::{RoomTopicBuildOptions, RoomTopicBuildReport, RoomTopicStore};
use std::collections::BTreeMap;
use std::sync::atomic::AtomicBool;

impl EstateCoordinator {
    pub(crate) fn room_topics_owed_rooms(&self, handle: &EstateHandle)
        -> Result<Vec<String>, SignalReadError> {
        let corpus = self.corpus_for(handle).ok_or_else(|| SignalReadError::Underlying("no corpus".into()))?;
        let (storage, vectors, _) = corpus.scoped_lsa_resources();
        let store = RoomTopicStore::new(storage, vectors);
        let mut owed = Vec::new();
        for (room, _) in self.room_topic_rooms(handle)? {
            let cohort = self.room_topic_cohort(handle, &room, 10_000_000)?;
            if cohort.len() < 3 { continue; }
            if store.needs_rebuild(&room, &cohort).map_err(SignalReadError::Underlying)? { owed.push(room); }
        }
        Ok(owed)
    }
    /// The room-topics duty batch: build up to `limit` of the rooms the duty
    /// census counts owed (`duty_owed_scopes`), each from one cohort read.
    /// A built room leaves the census's list; a refused build (over budget,
    /// no vocabulary) is reported, stays owed, and is not attempted again
    /// until the duty is counted fresh, so it neither counts toward `limit`
    /// nor stops the rooms after it; a room found settled since the count
    /// leaves the list unbuilt. Returns the report of every build attempted.
    pub fn run_room_topics_batch(&self, handle: &EstateHandle, limit: usize, now_millis: i64)
        -> Result<BTreeMap<String, RoomTopicBuildReport>, SignalReadError> {
        let corpus = self.corpus_for(handle).ok_or_else(|| SignalReadError::Underlying("no corpus".into()))?;
        let (storage, vectors, _) = corpus.scoped_lsa_resources();
        let store = RoomTopicStore::new(storage, vectors);
        let owed = self.duty_owed_scopes(handle, DutyKind::RoomTopics, now_millis)
            .map_err(|e| SignalReadError::Underlying(format!("{e:?}")))?;
        let mut reports = BTreeMap::new();
        let mut built = 0usize;
        let cancel = AtomicBool::new(false);
        let options = RoomTopicBuildOptions::default();
        for room in owed {
            if built >= limit { break; }
            let eligible = self.room_topic_eligible(handle, &room, options.max_documents)?;
            let membership = Self::room_topic_membership(&eligible);
            let cohort = self.room_topic_documents(handle, eligible)?;
            if cohort.len() < 3 || !store.needs_rebuild(&room, &cohort).map_err(SignalReadError::Underlying)? {
                self.duty_scope_paid(handle, DutyKind::RoomTopics, &room);
                continue;
            }
            let report = self.build_room_topics(handle, &room, &cohort, &membership, now_millis, &options, &cancel)?;
            if report.completed {
                self.duty_scope_paid(handle, DutyKind::RoomTopics, &room);
                built += 1;
            } else {
                self.duty_scope_refused(handle, DutyKind::RoomTopics, &room);
            }
            reports.insert(room, report);
        }
        Ok(reports)
    }
}
