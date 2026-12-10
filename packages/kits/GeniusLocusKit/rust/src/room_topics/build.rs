// room_topics/build.rs — the EstateCoordinator room-topic build: the cohort
// revision, the membership check and the store build.

use super::RoomTopicCandidate;
use crate::signal_read::SignalReadError;
use crate::{EstateCoordinator, EstateHandle};
use corpus_kit::content::content_digest;
use corpus_kit_providers::room_topic_store::{RoomTopicBuildOptions, RoomTopicBuildReport,
    RoomTopicDocument, RoomTopicStore};
use std::sync::atomic::AtomicBool;

impl EstateCoordinator {
    fn room_topic_revision(rows: &[RoomTopicDocument], room_id: &str) -> String {
        let identities = rows.iter().map(|r| format!("{}:{}:{}:{}:{}:{}",
            r.id, r.chest_id, r.revision, r.digest, r.raw_state, r.raw_sensitivity))
            .collect::<Vec<_>>().join("\n");
        content_digest(&format!("{}\n{identities}", room_id.to_lowercase()))
    }
    /// The room's admitted membership from the drawer rows alone (id, chest,
    /// state, tier per admitted drawer, in id order): what a build's
    /// still-current check compares, so the check is one indexed room read
    /// and never a second resolution of every source record. A drawer's
    /// content is immutable per id (`LocusDrawerContentSource`), so the
    /// same membership is the same cohort.
    pub(super) fn room_topic_membership(eligible: &[RoomTopicCandidate]) -> Vec<(String, String, i64, i64)> {
        eligible.iter().map(|c| (c.id.clone(), c.chest_id.clone(), c.state, c.tier)).collect()
    }
    pub fn rebuild_room_topics(&self, handle: &EstateHandle, room_id: &str,
        now_millis: i64, options: &RoomTopicBuildOptions, should_cancel: &AtomicBool)
        -> Result<RoomTopicBuildReport, SignalReadError> {
        let eligible = self.room_topic_eligible(handle, room_id, options.max_documents)?;
        let membership = Self::room_topic_membership(&eligible);
        let cohort = self.room_topic_documents(handle, eligible)?;
        self.build_room_topics(handle, room_id, &cohort, &membership, now_millis, options, should_cancel)
    }
    /// Build the room's topics from a cohort already read: the cohort is
    /// loaded once per build, and the store's still-current checks re-read
    /// only the room's admitted membership.
    pub(super) fn build_room_topics(&self, handle: &EstateHandle, room_id: &str, cohort: &[RoomTopicDocument],
        membership: &[(String, String, i64, i64)], now_millis: i64, options: &RoomTopicBuildOptions,
        should_cancel: &AtomicBool) -> Result<RoomTopicBuildReport, SignalReadError> {
        let corpus = self.corpus_for(handle).ok_or_else(|| SignalReadError::Underlying("no corpus".into()))?;
        let (storage, vectors, _) = corpus.scoped_lsa_resources();
        let revision = Self::room_topic_revision(cohort, room_id);
        RoomTopicStore::new(storage, vectors).build(room_id, &revision, cohort, options,
            now_millis, || {
                let current = self.room_topic_eligible(handle, room_id, options.max_documents)
                    .map_err(|e| format!("{e:?}"))?;
                Ok(Self::room_topic_membership(&current) == membership)
            }, should_cancel).map_err(SignalReadError::Underlying)
    }
}
