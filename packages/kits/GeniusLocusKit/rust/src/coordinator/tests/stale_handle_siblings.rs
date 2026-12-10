//! Stale handles are refused without mounting a queue or storing a transport; the two owed
//! reads (basis_retrain_owed, encode_unqueued_owed) answer their defaults instead.
//! It reads `serve_transports`, which is private to the coordinator, and `dreaming_queues`,
//! which is `pub(crate)`, so it stays a lib test until a public seam exposes those registries.

use super::{support::open_one, *};
use crate::brain::duty_queue::DutyKind;
use crate::derivations::{SourceRevision, WorkKey};
use crate::preferred_worker::{ProviderUpgradeState, ProviderUpgradeTicket, QualifiedWorkerProfile};
use crate::signal_read::SignalReadError;

#[test]
fn stale_handle_verbs_refuse_and_leave_no_registry_entries() {
    let work = WorkKey::new(SourceRevision::new("estate", "source", "digest", "context"),
        "fact-extraction", "recipe", "catalog", "policy");
    let profile = QualifiedWorkerProfile {
        task_id: "fact-extraction".into(), language: "en".into(), shape_ids: Default::default(),
        package_id: "package".into(), provider_recipe_id: "recipe".into(), contract_version: 1,
        quality_profile_id: "quality".into(), rank: 1,
    };
    let ticket = ProviderUpgradeTicket::new(work, "result".into(), profile, 0).unwrap();
    let verbs = [
        "reclaim_stale_duty_jobs", "drain_duty", "enqueue_duty_retrain",
        "enqueue_duty_facts", "pay_duty_until_settled", "rebuild_all_container_centroid_lanes",
        "rebuild_container_centroids", "remove_container_centroid_sources",
        "fold_container_centroid_sources", "query_container_signal", "finish_upgrade_accepted",
        "finish_upgrade_rejected", "provider_upgrade_owed_count", "prepare_provider_upgrade_batch",
        "mount_dreaming_queue", "set_dreaming_hlc_for_testing", "claim_duty_jobs", "query_arctic_signal", "query_scoped_lsa",
        "rebuild_wing_lsa", "rebuild_wing_lexicon", "basis_retrain_owed", "encode_unqueued_owed", "encode_owed_fact_vectors",
    ];
    let mut failures = Vec::new();
    for state in ["closed", "never opened"] {
        for verb in verbs {
            // Isolate each row so a leaked queue cannot mask or contaminate another verb.
            let (mut kit, closed) = open_one();
            kit.close(&closed).unwrap();
            let handle = if state == "closed" { closed } else { EstateHandle::new([7; 16], 0, 100).unwrap() };
            let not_open = GeniusLocusKitError::EstateNotOpen { estate_uuid: handle.estate_uuid };
            let signal_error = SignalReadError::Underlying(format!("{not_open:?}"));
            let string_error = "estate not open".to_string();
            macro_rules! check {
                ($call:expr, $error:expr) => {{
                    let got = $call.map(|_| ());
                    (got == Err($error), format!("{got:?}"))
                }};
            }
            let (correct, got) = match verb {
                "reclaim_stale_duty_jobs" => check!(kit.reclaim_stale_duty_jobs(&handle), not_open),
                "drain_duty" => check!(kit.drain_duty(&handle, DutyKind::RetrainBasis, 0), not_open),
                "enqueue_duty_retrain" => check!(kit.enqueue_duty(&handle, DutyKind::RetrainBasis, 0), not_open),
                "enqueue_duty_facts" => check!(kit.enqueue_duty(&handle, DutyKind::FactsBackfill, 0), not_open),
                "pay_duty_until_settled" => check!(kit.pay_duty_until_settled(&handle, DutyKind::RetrainBasis, 0), not_open),
                "rebuild_all_container_centroid_lanes" => check!(kit.rebuild_all_container_centroid_lanes(&handle, 0, 100), signal_error),
                "rebuild_container_centroids" => check!(kit.rebuild_container_centroids(&handle, 0, 100), signal_error),
                "remove_container_centroid_sources" => check!(kit.remove_container_centroid_sources(&handle, &["source".into()], 0), signal_error),
                "fold_container_centroid_sources" => check!(kit.fold_container_centroid_sources(&handle, &["source".into()], 0), signal_error),
                "query_container_signal" => check!(kit.query_container_signal(&handle, "query", &Filter::Unconfirmed, 1, None), signal_error),
                "finish_upgrade_accepted" => check!(kit.finish_provider_upgrade(&handle, &ticket, ProviderUpgradeState::Accepted, 0), string_error),
                "finish_upgrade_rejected" => check!(kit.finish_provider_upgrade(&handle, &ticket, ProviderUpgradeState::Rejected, 0), string_error),
                "provider_upgrade_owed_count" => check!(kit.provider_upgrade_owed_count(&handle, "fact-extraction"), string_error),
                "prepare_provider_upgrade_batch" => check!(kit.prepare_provider_upgrade_batch(&handle, "fact-extraction", 1, 0), string_error),
                "mount_dreaming_queue" => { kit.mount_dreaming_queue(&handle); (true, "()".into()) },
                // The HLC lives in the dreaming_queues tuple, so the queue check below covers it.
                "set_dreaming_hlc_for_testing" => {
                    kit.set_dreaming_hlc_for_testing(&handle, substrate_types::hlc::HLCGenerator::new(7));
                    (true, "()".into())
                },
                "claim_duty_jobs" => check!(kit.claim_duty_jobs(&handle, DutyKind::RetrainBasis, 0), not_open),
                "query_arctic_signal" => check!(kit.query_arctic_signal(&handle, "query", &Filter::Unconfirmed, 1, None), signal_error),
                "query_scoped_lsa" => check!(kit.query_scoped_lsa(&handle, "query", &["wing".into()], &Filter::Unconfirmed, 1, None, None), signal_error),
                "rebuild_wing_lsa" => check!(kit.rebuild_wing_lsa(&handle, "wing", 0, 100), signal_error),
                "rebuild_wing_lexicon" => check!(kit.rebuild_wing_lexicon(&handle, "wing", 0, 100), signal_error),
                "basis_retrain_owed" => {
                    let got = kit.basis_retrain_owed(&handle);
                    (got == Ok(false), format!("{got:?}"))
                },
                "encode_unqueued_owed" => {
                    let got = kit.encode_unqueued_owed(&handle);
                    (got == Ok(0), format!("{got:?}"))
                },
                "encode_owed_fact_vectors" => check!(kit.encode_owed_fact_vectors(&handle, 0), not_open),
                _ => unreachable!(),
            };
            let queue = kit.dreaming_queues.borrow().contains_key(&handle);
            let transport = kit.serve_transports.borrow().contains_key(&handle);
            if !correct || queue || transport {
                failures.push(format!("{state}, {verb}: got {got}, queue={queue}, transport={transport}"));
            }
        }
    }
    assert!(failures.is_empty(), "{failures:#?}");
}

#[test]
fn stale_handle_transport_setter_keeps_stdio_and_stores_nothing() {
    let mut failures = Vec::new();
    for state in ["closed", "never opened"] {
        let (mut kit, closed) = open_one();
        kit.close(&closed).unwrap();
        let handle = if state == "closed" { closed } else { EstateHandle::new([7; 16], 0, 100).unwrap() };
        kit.set_serve_transport(&handle, ServeTransport::Resident);
        let got = kit.serve_transport(&handle);
        let stored = kit.serve_transports.borrow().contains_key(&handle);
        if got != ServeTransport::Stdio || stored {
            failures.push(format!("{state}: transport={got:?}, stored={stored}"));
        }
    }
    assert!(failures.is_empty(), "{failures:#?}");
}
