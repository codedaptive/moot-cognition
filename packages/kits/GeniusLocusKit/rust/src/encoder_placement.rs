//! Where each of an estate's encoders runs, as one read: the span encoder
//! (the Arctic recall and duty encoder) and the cross encoder (the MiniLM
//! pair classifier behind the retrieval-time rerank stage), each for both
//! lanes (`EncoderLane`: recall, bulk). The serve runtime prints one stderr
//! line per report after encoder activation and the estate status carries
//! the list.
//!
//! Each report names the unit its lane requested (`encoder.compute_unit` for
//! the recall lane, `encoder.bulk_compute_unit` for the bulk lane, both
//! `neural-engine` by default; `encoder_compute_units.rs`) and the unit it
//! runs on. While the two units match, the bulk lane shares the recall lane's
//! encoder and reports its placement; otherwise the bulk lane reports its own
//! encoder, or `not-loaded` while none is held (built on first bulk use,
//! released when the span-encode queue is empty).
//!
//! The unit is the seam's `compute_placement()` (CorpusKit
//! `ComputePlacement`): the ONNX Runtime seams report the unit of the provider
//! list a session accepted, with the requested unit's refusal as the fallback
//! reason off it; a candle seam asked for the engine or the GPU reports the
//! CPU fallback, and a seam with no report (candle asked for the CPU, a test
//! double) is printed as `cpu`. The cross encoder is checked at open and
//! loaded at its first rerank, so until then (and after an idle release) it
//! reports `not-loaded` with no reason, meaning lane on, idle; a missing or
//! mismatched model reports `not-loaded` with `model_unavailable` (lane off)
//! and a failed load `not-loaded` with `temporarily_unavailable` (a retry is
//! pending).

mod encoder_placement_kind;
mod encoder_placement_report;
mod encoder_placement_unit;
mod encoder_placements;

pub use encoder_placement_kind::EncoderPlacementKind;
pub use encoder_placement_report::EncoderPlacementReport;
pub use encoder_placement_unit::EncoderPlacementUnit;
