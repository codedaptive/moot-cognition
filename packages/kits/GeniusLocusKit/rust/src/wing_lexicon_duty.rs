//! Locus-owned P06 cohort admission and public Q05 term/recall paths.

mod batch;
mod eligibility;
mod expand;
mod fold_mutation;
mod install_observer;
mod owed_wings;
mod query;
mod read_sources_placement;
mod rebuild;
mod recall;
mod sources_placement;
mod wing_lexicon_max_documents;
mod wing_lexicon_mutation_observer;
mod wing_lexicon_mutation_session;

pub(crate) use sources_placement::SourcesPlacement;
pub(crate) use wing_lexicon_max_documents::WING_LEXICON_MAX_DOCUMENTS;
pub(crate) use wing_lexicon_mutation_observer::WingLexiconMutationObserver;
pub(crate) use wing_lexicon_mutation_session::WingLexiconMutationSession;

#[cfg(test)]
mod capture_batch_wing_lexicon_tests;
