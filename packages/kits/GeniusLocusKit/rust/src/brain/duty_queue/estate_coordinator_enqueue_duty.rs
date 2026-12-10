// brain/duty_queue/estate_coordinator_enqueue_duty.rs — the coordinator's
// single-occupancy duty producer.

use super::DutyKind;
use crate::brain::send_stamp::send_stamp;
use crate::coordinator::{EstateCoordinator, GeniusLocusKitError};
use crate::EstateHandle;

impl EstateCoordinator {
    /// Queue one job for `kind` on this estate. Returns `true` when a job was
    /// sent, `false` when one is already queued (in this process's set, or
    /// debt-driven duties, the estate owes nothing. Returns
    /// `Err(GeniusLocusKitError::CounterExhausted)` when the HLC refuses the
    /// job's stamp: nothing is sent, the generator is unchanged and the kind
    /// is not marked queued. A stale handle (closed or never opened) fails
    /// with `EstateNotOpen` and mounts no queue.
    pub fn enqueue_duty(&self, handle: &EstateHandle, kind: DutyKind, now_millis: i64) -> Result<bool, GeniusLocusKitError> {
        self.estate_for(handle)?;
        if self.duty_queued.borrow().get(handle).is_some_and(|set| set.contains(&kind)) {
            return Ok(false);
        }
        if kind.debt_driven() && self.duty_debt_at(handle, kind, now_millis)? == 0 {
            return Ok(false);
        }
        // Owed work may all be in flight or backing off; the status fold
        // says whether a batch can run now. Read only when debt is owed, so
        // a settled estate never pays the fold.
        if kind == DutyKind::FactExtraction && self.fact_extraction_work_status(handle, now_millis)?.runnable == 0 {
            return Ok(false);
        }
        self.ensure_dreaming_queue(handle);
        // Single occupancy is durable: a job left pending by an earlier
        // process is this process's job, not a reason to queue another.
        let pending = {
            let map = self.dreaming_queues.borrow();
            let Some((queue, _)) = map.get(handle) else {
                return Err(Self::duty_failure(kind, "queue entry missing after ensure_dreaming_queue".to_string()));
            };
            queue
                .pending_count_for_stream(&kind.stream_id())
                .map_err(|e| Self::duty_failure(kind, format!("pending count: {e:?}")))?
        };
        if pending > 0 {
            self.duty_queued.borrow_mut().entry(handle.clone()).or_default().insert(kind);
            return Ok(false);
        }
        let payload = serde_json::json!({
            "estateUUID": uuid::Uuid::from_bytes(handle.estate_uuid).hyphenated().to_string().to_uppercase(),
            "duty": kind.wire_name(),
        });
        let payload = serde_json::to_vec(&payload)
            .map_err(|e| Self::duty_failure(kind, format!("payload: {e}")))?;
        let mut extensions = serde_json::Map::new();
        extensions.insert("duty".to_string(), serde_json::Value::String(kind.wire_name().to_string()));
        let mut map = self.dreaming_queues.borrow_mut();
        let Some((queue, hlc)) = map.get_mut(handle) else {
            return Err(Self::duty_failure(kind, "queue entry missing after ensure_dreaming_queue".to_string()));
        };
        let job = queuekit::Job {
            id: queuekit::JobId(uuid::Uuid::new_v4().simple().to_string()),
            stream_id: kind.stream_id(),
            submitted_at: send_stamp(hlc, now_millis)?,
            priority: 40,
            payload,
            extensions,
        };
        queue.send(&job).map_err(|e| Self::duty_failure(kind, format!("send: {e:?}")))?;
        drop(map);
        self.duty_queued.borrow_mut().entry(handle.clone()).or_default().insert(kind);
        Ok(true)
    }

    /// Queue every resident duty the estate currently owes. Called before the
    /// signal tick so the resident's cadence pays debt through the queue. The
    /// retrain is queued only while the corpus owes one and this open's last
    /// recorded retrain (`reindex_corpus`, or `record_retrain_outcome`) did not
    /// degrade (none yet counts as not degraded): a
    /// retrain that kept the serving basis stays owed without being run again
    /// on every tick.
    pub fn enqueue_owed_duties(&self, handle: &EstateHandle, now_millis: i64) -> Result<(), GeniusLocusKitError> {
        for kind in DutyKind::RESIDENT {
            if kind == DutyKind::RetrainBasis {
                if self.last_reindex_completed.borrow().get(handle) == Some(&false)
                    || self.duty_debt_at(handle, kind, now_millis)? == 0 { continue; }
            }
            self.enqueue_duty(handle, kind, now_millis)?;
        }
        Ok(())
    }
}
