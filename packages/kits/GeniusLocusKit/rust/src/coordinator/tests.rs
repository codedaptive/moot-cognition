// INTENTIONAL SINGLE-PROVIDER: these coordinator tests
// assert estate wiring, mount-state, and lifecycle — NOT recall content — so
// they provision with an explicit `vec![EmbeddingModelConfig::Deterministic]`.
// A single deterministic signal is sufficient and keeps these tests off the
// five-signal default ensemble that `corpus-kit-providers` supplies
// (`default_ensemble()`). The per-signal fusion / recall-un-pinning is proven in the dedicated end-to-end
// payoff test, not here.

use super::*;
use locus_kit::drawer_operational::CaptureChannel;
use locus_kit::drawer_store_inmemory::InMemoryDrawerStore;
use locus_kit::filter::{Filter, HydrationLevel, Ordering};
use substrate_types::RowState;

mod support;
mod stale_handle_siblings;
mod normalize_column;
mod verb_error_remap;
mod sentence_timestamps;
mod encoder_lane_off;
mod span_encoder_census;
mod verbs;
mod recall_tunnels;
mod conflict_sweep;
mod conflict_tunnel_lifecycle;
mod associate_sweep;
mod non_drawer_recall;
mod provision;
mod provision_lifecycle;
mod accelerators;
mod topology_provider;
mod topology_provider_g5;
mod fact_timeline;
mod hunt;
mod review_ladder;
mod capture_stamps;
mod selected_proposal;
mod corpus_lane;
mod locus_rank;
mod typed_write_boundary;
mod file_dataset;
mod unlock_ceiling;
#[cfg(feature = "test-seams")]
mod pre_read_faults;
mod expunge_checkpoint;
mod revoke_grant;
