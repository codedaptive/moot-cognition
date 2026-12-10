//! `EstateCoordinator::enqueue_dreaming_item`: Enqueue a dreaming item for the surfaced drawer set,
//! if the set qualifies.

use super::*;

impl EstateCoordinator {
    /// Enqueue a dreaming item for the surfaced drawer set, if the set qualifies.
    ///
    /// Guard (spec §12.2): enqueue only when the deduplicated drawer id set has
    /// ≥ 2 distinct ids. Fewer than 2 → no-op.
    ///
    /// Payload: `DreamingItem` encoded as JSON — `recall_event_id` (fresh UUID,
    /// 32-hex) and `drawer_ids` (surfaced ids in result order). Stamped with a
    /// monotone HLC derived from `now`. Submitted as `stream_id = "dreaming"` with
    /// priority 50.
    ///
    /// `now` is passed to `send_stamp` without conversion, so it must be in the
    /// HLC physical-time unit (epoch milliseconds).
    ///
    /// Takes `&self` via `RefCell` interior mutability on `dreaming_queues` so it
    /// can be called from `recall_scored` (which is `&self`). The `RefCell` borrow
    /// is held only for the duration of the `send` call; no other code path holds a
    /// simultaneous borrow (the coordinator is accessed under the transport lock).
    ///
    /// Failures are non-fatal: logged to stderr, recall result unaffected. A
    /// refused HLC stamp withholds the item (best-effort, S-673).
    pub(super) fn enqueue_dreaming_item(
        &self,
        handle: &EstateHandle,
        drawers: &[Drawer],
        now: i64,
    ) {
        // Deduplicate ids while preserving result order (first occurrence wins).
        let mut seen = std::collections::HashSet::new();
        let distinct_ids: Vec<String> = drawers
            .iter()
            .filter(|d| seen.insert(d.id.clone()))
            .map(|d| d.id.clone())
            .collect();

        // Guard: fewer than 2 distinct ids → no pair possible, skip enqueue.
        if distinct_ids.len() < 2 {
            return;
        }

        let item = DreamingItem {
            // 32-hex UUID (no hyphens), matching the JobId shape convention used
            // by the signal lane (uuid::Uuid::new_v4().simple().to_string()).
            recall_event_id: uuid::Uuid::new_v4().simple().to_string(),
            drawer_ids: distinct_ids,
        };
        let payload = match serde_json::to_vec(&item) {
            Ok(p) => p,
            Err(e) => {
                eprintln!(
                    "DreamingQueue: DreamingItem serialization failed (estate {:?}): {:?}",
                    handle.estate_uuid, e
                );
                return;
            }
        };

        // Lazy-mount the dreaming queue for this estate. Returns immediately if
        // already mounted; idempotent. Uses RefCell interior mutability so this
        // call site can remain &self (matching recall_scored's &self signature).
        self.ensure_dreaming_queue(handle);

        // Borrow the map mutably for the HLC send + queue send. The borrow
        // is scoped to this block and released before we return. No other
        // code path holds a simultaneous mutable borrow — the coordinator is
        // single-threaded under the transport lock.
        let mut map = self.dreaming_queues.borrow_mut();
        let (queue, hlc) = match map.get_mut(handle) {
            Some(entry) => entry,
            None => {
                // ensure_dreaming_queue inserts an entry for every open estate
                // (SQLite or InMemory) but none for a stale handle (closed or never
                // opened). Either way there is no queue to send to — log and bail.
                eprintln!(
                    "DreamingQueue: queue entry missing after ensure_dreaming_queue (estate {:?})",
                    handle.estate_uuid
                );
                return;
            }
        };

        // HLC physical time and the `now` parameter from dispatch are both epoch
        // milliseconds, so the value needs no conversion.
        let submitted_at = match crate::brain::send_stamp::send_stamp(hlc, now) {
            Ok(stamp) => stamp,
            Err(e) => {
                eprintln!(
                    "DreamingQueue: dreaming item withheld, HLC refused a stamp (estate {:?}): {e:?}",
                    handle.estate_uuid
                );
                return;
            }
        };
        let job = queuekit::Job {
            id: queuekit::JobId(uuid::Uuid::new_v4().simple().to_string()),
            stream_id: queuekit::StreamId("dreaming".to_string()),
            submitted_at,
            priority: 50,
            payload,
            extensions: serde_json::Map::new(),
        };

        if let Err(e) = queue.send(&job) {
            eprintln!(
                "DreamingQueue: dreaming enqueue failed (estate {:?}): {:?}",
                handle.estate_uuid, e
            );
        }
    }
}
