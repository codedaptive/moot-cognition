//! Opt-in bounded FDC scoring, immutable derivation results, current-source review.

mod activation;
mod apply;
mod derivation_checks;
mod lattice_apply_disposition;
mod lattice_apply_request;
mod lattice_apply_result;
mod lattice_score_batch_report;
mod lattice_scorer_activation;
mod lattice_suggestion;
mod lattice_verb_error;
mod review;
mod run_lattice_score_batch_with_execution;
mod score_batch_entry;

pub use lattice_apply_disposition::LatticeApplyDisposition;
pub use lattice_apply_request::LatticeApplyRequest;
pub use lattice_apply_result::LatticeApplyResult;
pub use lattice_score_batch_report::LatticeScoreBatchReport;
pub use lattice_scorer_activation::LatticeScorerActivation;
pub use lattice_suggestion::LatticeSuggestion;
pub use lattice_verb_error::LatticeVerbError;
