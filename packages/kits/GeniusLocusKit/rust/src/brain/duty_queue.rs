//! duty_queue.rs — the patient form of the estate's row-debt duties.
//!
//! Every long-running function passes through QueueKit so it is resumable.
//! Each duty below has a queued form on the shared per-estate `queue.sqlite`
//! (the same PersistenceKit backend the encode and dreaming streams use), one
//!
//!   duty-span-encode      one batch of `run_span_encode_batch`
//!   duty-subject-backfill one batch of `subject_backfill_sweep`
//!   duty-facts-backfill   one pass of `backfill_ssc_facts`
//!   duty-fact-extraction  one batch of `run_fact_extraction_batch`
//!   duty-retrain-basis    one `reindex_corpus`
//!   duty-anomaly-sweep    one batch of `run_anomaly_sweep_batch` (containers)
//!   duty-chest-rebin      one batch of `run_chest_rebin_batch` (rooms)
//!
//! A duty job means "pay one batch of this estate's debt for this duty". The
//! debt predicate (bit 27 clear, subject NULL, ssc_facts NULL, bit 28 clear)
//! is the cursor: a batch is idempotent, so a job reclaimed after a crash
//! simply runs again and the estate converges. The inline functions remain
//! the inline path; here they are the batch body
//! a claimed job runs.
//!
//! Producer: `enqueue_duty` sends one job when the estate owes work on that
//! duty and this process has not already queued one (single occupancy per
//! estate and duty; a duplicate after a restart is harmless because batches
//! are idempotent). Drainer: `drain_duty` claims the stream's jobs under the
//! duty's claim lease (brain/duty_claim_lease.rs), runs one batch for them,
//! work forward. The resident queues every owed resident duty before its
//! signal tick; `pay_duty_until_settled` is the settle loop, the bulk path (`mootx01 drain`,
//! `mootx01 upgrade`); `pay_duty_until_settled_clocked` runs it against an
//! optional caller clock and waits out a near fact-extraction retry.
//! "Impatient" names only the single-record write mode, never a duty
//! (§ DUTY_LIFECYCLE).

mod duty_checkpoint_wal_pages;
mod duty_drain_report;
mod duty_kind;
mod duty_limits;
mod duty_limits_by_handle;
mod duty_queued;
mod estate_coordinator_claim_duty_jobs;
mod estate_coordinator_drain_duty;
mod estate_coordinator_drain_duty_body;
mod estate_coordinator_duty_checkpoint_targets;
mod estate_coordinator_duty_debt;
mod estate_coordinator_duty_limits;
mod estate_coordinator_enqueue_duty;
mod estate_coordinator_pay_duty;
mod estate_coordinator_pay_duty_clocked;
mod estate_coordinator_run_duty_batch;
mod with_deferred_duty_checkpoints;

pub use duty_checkpoint_wal_pages::DUTY_CHECKPOINT_WAL_PAGES;
pub use duty_drain_report::DutyDrainReport;
pub use duty_kind::DutyKind;
pub use duty_limits::DutyLimits;
pub use duty_limits_by_handle::DutyLimitsByHandle;
pub use duty_queued::DutyQueued;
pub(crate) use with_deferred_duty_checkpoints::with_deferred_duty_checkpoints;
