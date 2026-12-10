// lattice_scoring/run_lattice_score_batch_with_execution.rs — the EstateCoordinator bounded scoring
// pass: owed sources, provider upgrades, scoring and the audited commit.
// Kept whole past 150 lines: the pass is one function, and cutting it is a logic edit.

use super::derivation_checks::{accepted_standing, artifact_valid, equals, policy_for_derivation, AcceptedStanding};
use super::LatticeScoreBatchReport;
use crate::{EstateCoordinator, EstateHandle};
use crate::derivations::{DerivationArtifactRef, DerivationCoverage, DerivationDisposition, DerivationIdentity,
    DerivationOutcome, DerivationResult, DerivationResultPart, DerivationSourceSnapshot, DerivationStore,
    SourceByteRange};
use crate::lattice_suggestion_adapter::{LatticeScorePolicy, LatticeSuggestionAdapter as A};
use crate::local_execution_eligibility::LocalExecutionRequest;
use lattice_lib::lattice_scoring::{LatticeLabelCatalog, LatticeScorer};
use persistence_kit::{IsolationLevel, StorageError, TypedValue};
use std::collections::BTreeMap;

impl EstateCoordinator {
    pub fn run_lattice_score_batch_with_execution(&self,handle:&EstateHandle,scorer:&dyn LatticeScorer,
        catalog:&LatticeLabelCatalog,policy:&LatticeScorePolicy,limit:usize,now_millis:i64,request:LocalExecutionRequest)->Result<LatticeScoreBatchReport,String> {
        let limit=if request==LocalExecutionRequest::ForegroundSingleSource {limit.min(1)}else{limit};
        if limit == 0 || limit > 32 || catalog.labels.is_empty() || catalog.catalog_id != policy.catalog_id
            || !policy.quality_ranks.contains_key(scorer.policy_profile_id())
            || !policy.minimum_score_by_profile.contains_key(scorer.policy_profile_id()) {
            return Err("invalid filing policy".into());
        }
        if !self.feature_preference(handle,A::TASK_ID)?.enabled {return Ok(LatticeScoreBatchReport::default())}
        let checkpoints=self.fact_checkpoints(handle).map_err(|e|format!("{e:?}"))?;
        let Some(_lease)=checkpoints.acquire_drain_lease(&crate::brain::duty_queue::DutyKind::LatticeScore.stream_id())
            .map_err(|e|e.to_string())? else {return Ok(LatticeScoreBatchReport::default())};
        self.refresh_lattice_provider_registration(handle,scorer,now_millis)?;
        let storage = self.inventory_snapshot_storage(handle).map_err(|e|format!("{e:?}"))?;
        let estate = self.estate_for(handle).map_err(|e|format!("{e:?}"))?;
        let derivations = DerivationStore::new(storage.clone());
        let estate_id = uuid::Uuid::from_bytes(handle.estate_uuid).to_string();
        let mut upgrades=BTreeMap::new();let mut upgrade_sources=vec![];
        for ticket in self.prepare_provider_upgrade_batch(handle,A::TASK_ID,limit,now_millis)? {
            let Some(source)=estate.get_drawer(&ticket.work_key.source_revision.source_id).map_err(|e|format!("{e:?}"))? else {continue};
            if A::work_key(A::source_revision(&estate_id,&source),policy)!=ticket.work_key {continue}
            upgrades.insert(source.id.clone(),ticket);upgrade_sources.push(source);
        }
        let mut report = LatticeScoreBatchReport::default();
        let mut worked = 0usize;
        let mut cursor: Option<String> = None;
        while report.scanned < 4_096 && worked < limit {
            let upgrade_page=!upgrade_sources.is_empty();
            let page=if upgrade_page {std::mem::take(&mut upgrade_sources)} else {
                estate.active_drawers_after(cursor.as_deref(), (4_096 - report.scanned).min(256)).map_err(|e|format!("{e:?}"))? };
            if page.is_empty() { break; }
            if !upgrade_page {cursor = page.last().map(|drawer| drawer.id.clone());}
            for source in page {
                if worked >= limit { break; }
                report.scanned += 1;
                if !A::eligible(source.adjective_bitmap, source.tombstoned_at.is_some())
                    || source.content.is_empty() { report.deferred += 1; continue; }
                let revision = A::source_revision(&estate_id, &source);
                let work = A::work_key(revision.clone(), policy);
                // A drawer whose udc code or parent id is not ASCII gives a
                // non-ASCII `context_revision`, which no envelope may carry: that
                // one source is deferred before the scorer runs, instead of failing
                // the envelope build and the whole pass.
                if !work.identifiers_are_ascii() { report.deferred += 1; continue; }
                let upgrade=upgrades.get(&source.id);
                let upgrade_context=upgrade.map(|ticket|self.provider_upgrade_context(handle,ticket)).transpose()?.flatten();
                if upgrade.is_some() && upgrade_context.is_none() {continue}
                // A readable accepted result settles the source; an invalid one
                // does not, and the new result replaces it, on the upgrade path too.
                let replacing = match accepted_standing(&derivations, &work, &source, catalog, policy)? {
                    AcceptedStanding::Invalid(id) => Some(id),
                    AcceptedStanding::Readable if upgrade.is_none() => continue,
                    AcceptedStanding::Readable | AcceptedStanding::Absent => None,
                };
                let digest = work.digest().map_err(|e|e.to_string())?;
                let prior = storage.row_store().query("derivation_results",
                    Some(&equals("derivation_results", "work_key_digest", &digest)), &[], None, None)
                    .map_err(|e|e.to_string())?;
                if upgrade.is_none() && prior.iter().any(|row| matches!(row.get("outcome"),
                    Some(TypedValue::Text(value)) if value == "filtered_negative" || value == "unsupported")) { continue; }
                worked += 1;
                if !self.feature_preference(handle,A::TASK_ID)?.enabled {report.deferred+=1;continue}
                let first_owed_at=if let Some(ticket)=upgrade {ticket.first_owed_at}else{self.worker_first_owed_at(&work,&checkpoints,now_millis)?};
                let coordination=if upgrade.is_some() {upgrade_context}else{self.preferred_worker_context(handle,A::TASK_ID)?};
                if let Some(context)=&coordination {
                    if context.configuration.language!=catalog.language {report.deferred+=1;continue}
                    let decision=context.admit_with_execution(&work,&[A::SHAPE_ID.to_string()].into(),first_owed_at,now_millis,
                        Some((scorer.package_id(),scorer.provider_recipe_id())),request)?;
                    if decision.execution!=crate::preferred_worker::WorkerExecution::Local {
                        if decision.execution==crate::preferred_worker::WorkerExecution::WaitingResource {report.waiting_resource+=1;report.waiting_resource_reason=Some(decision.reason.into());}
                        report.deferred+=1;continue
                    }
                }
                let revision_digest = revision.digest().map_err(|e|e.to_string())?;
                let score_request = lattice_lib::lattice_scoring::LatticeScoreRequest::new(&revision_digest,
                    &source.content, &source.udc_code, catalog.clone(), catalog.labels.len().min(8),
                    catalog.labels.len().min(32 * scorer.label_limit()));
                let eligibility=self.local_execution_eligibility(handle,A::TASK_ID,request)?;
                if !eligibility.runnable() {report.waiting_resource+=1;report.waiting_resource_reason=Some(eligibility.reason.into());report.deferred+=1;continue}
                let score=match scorer.score(&score_request) {
                    Ok(score)=>score,Err(error)=>{
                        if let Some(ticket)=upgrade {self.finish_provider_upgrade(handle,ticket,crate::preferred_worker::ProviderUpgradeState::Rejected,now_millis)?;}
                        return Err(error);
                    }
                };
                if score.source_revision != revision_digest || score.catalog_id != catalog.catalog_id
                    || score.package_id != scorer.package_id()
                    || score.provider_recipe_id != scorer.provider_recipe_id()
                    || score.policy_profile_id != scorer.policy_profile_id() {
                    return Err("mismatched filing result".into());
                }
                let approved = A::valid_score(&score, catalog, policy);
                let outcome = A::outcome(score.disposition, approved);
                if !self.feature_preference(handle,A::TASK_ID)?.enabled {report.deferred+=1;continue}
                if let Some(current)=self.preferred_worker_context(handle,A::TASK_ID)? {
                    let decision=current.status_with_execution(&work,&[A::SHAPE_ID.to_string()].into(),first_owed_at,now_millis,request)?;
                    if decision.execution!=crate::preferred_worker::WorkerExecution::Local {
                        if decision.execution==crate::preferred_worker::WorkerExecution::WaitingResource {report.waiting_resource+=1;report.waiting_resource_reason=Some(decision.reason.into());}
                        report.deferred+=1;continue
                    }
                }
                if let Some(ticket)=upgrade {if self.provider_upgrade_context(handle,ticket)?.is_none() {report.deferred+=1;continue}}
                let complete = outcome == DerivationOutcome::CompleteWithResults;
                let coverage = DerivationCoverage::new(vec![A::SHAPE_ID.into()],
                    if complete { BTreeMap::from([(A::SHAPE_ID.into(),
                        vec![SourceByteRange::new(0, source.content.len() as i64)])]) }
                    else { BTreeMap::new() }, Vec::new(), complete,
                    if complete { None } else { Some(format!("{:?}",score.disposition)) });
                let bytes = if complete { DerivationIdentity::canonical_data_swift_numbers(&score).map_err(|e|e.to_string())? }
                    else { Vec::new() };
                // `contract_version` stays 1: the kind carries the format version.
                let reference = DerivationArtifactRef::new(A::ARTIFACT_ID, A::ARTIFACT_KIND, 1,
                    DerivationIdentity::raw_digest(&bytes), bytes.len() as i64, 1);
                let result = DerivationResult::new(work, coordination.as_ref().map(|c|c.configuration.local_device_id.as_str()).unwrap_or("local"), &score.package_id,
                    &score.provider_recipe_id, &score.policy_profile_id, outcome, coverage,
                    if complete { vec![reference] } else { Vec::new() }, now_millis)
                    .map_err(|e|e.to_string())?;
                derivations.stage(&result).map_err(|e|e.to_string())?;
                if !complete {
                    if let Some(ticket)=upgrade {self.finish_provider_upgrade(handle,ticket,crate::preferred_worker::ProviderUpgradeState::Rejected,now_millis)?;}
                    if matches!(outcome, DerivationOutcome::FilteredNegative | DerivationOutcome::Unsupported) {
                        report.negative += 1;
                    } else { report.deferred += 1; }
                    continue;
                }
                derivations.stage_part(&DerivationResultPart::new(&result.result_id,
                    A::ARTIFACT_ID, 0, bytes)).map_err(|e|e.to_string())?;
                let snapshot = DerivationSourceSnapshot::new(revision, &source.content, true, true);
                let prepared = derivations.prepare(&result.result_id, Some(&snapshot),
                    &policy_for_derivation(policy), Some(&|result, artifacts, source| {
                        Ok(artifact_valid(result, artifacts, source, catalog, policy))
                    })).map_err(|e|e.to_string())?;
                if prepared.disposition != DerivationDisposition::Ready { report.deferred += 1; continue; }
                let Some(prepared) = prepared.prepared else { report.deferred += 1; continue; };
                let mut disposition = DerivationDisposition::Stale;
                storage.transaction(IsolationLevel::Serializable, &mut |transaction| {
                    let rows = transaction.row_store();
                    let row = rows.query("drawers", Some(&equals("drawers", "id", &source.id)),
                        &[], Some(1), None)?.into_iter().next();
                    if let Some(snapshot) = row.as_ref().and_then(|row| A::snapshot(&estate_id, &source.id, row)) {
                        disposition = match replacing.as_deref() {
                            Some(invalid) => DerivationStore::commit_replacing_invalid(&prepared, &snapshot, rows.as_ref(), invalid),
                            None => DerivationStore::commit(&prepared, &snapshot, rows.as_ref()),
                        }.map_err(|e|StorageError::InvalidQuery { detail:e.to_string() })?;
                    }
                    Ok(())
                }).map_err(|e|e.to_string())?;
                if let Some(ticket)=upgrade {self.finish_provider_upgrade(handle,ticket,
                    if disposition==DerivationDisposition::Accepted {crate::preferred_worker::ProviderUpgradeState::Accepted}else{crate::preferred_worker::ProviderUpgradeState::Rejected},now_millis)?;}
                if disposition == DerivationDisposition::Accepted { report.scored += 1; }
                else { report.deferred += 1; }
            }
        }
        Ok(report)
    }
}
