// CrossEncoderLane: what an estate holds for the cross encoder.

use std::path::PathBuf;
use std::sync::Arc;

use corpus_kit::encoder::PairScorer;

/// What an estate holds for the cross encoder.
pub(crate) enum CrossEncoderLane {
    /// The check failed (the `cross_encoder_stage::reason` value).
    Off { reason: String },
    /// The check passed; nothing is loaded. `directory` is the checked model directory.
    Idle { directory: PathBuf },
    /// Loaded. `directory` is `None` for a scorer a host or test registered,
    /// which has nothing to reload from and is never released.
    Resident { scorer: Arc<dyn PairScorer>, directory: Option<PathBuf>, last_used_millis: i64 },
    /// A load failed; no attempt before `retry_at_millis`.
    Retrying { directory: PathBuf, failures: u32, retry_at_millis: i64 },
}
