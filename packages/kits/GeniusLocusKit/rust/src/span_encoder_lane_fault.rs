//! Which span-encoder errors end the encoder lane for the rest of an open.
//! CorpusKit's contract (EncoderError, CORPUSKIT_SPEC 12.2): a call that
//! overran its bound (`DeadlineExceeded`) left a runtime call running that
//! cannot be cancelled, and a model marked dead (`ModelDead`) stays dead.
//! Nothing loads again beside a stuck call, so either error turns the lane
//! off until the estate reopens. Twin of Swift `SpanEncoderLaneFault`.

use corpus_kit::encoder::EncoderError;

/// True exactly for `EncoderError::DeadlineExceeded` and
/// `EncoderError::ModelDead`, decided by the variant, never the text.
pub(crate) fn is_lane_fatal(error: &EncoderError) -> bool {
    matches!(error, EncoderError::DeadlineExceeded(_) | EncoderError::ModelDead(_))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn is_lane_fatal_holds_for_the_two_final_variants_only() {
        let rows = [
            (EncoderError::DeadlineExceeded("load".into()), true),
            (EncoderError::ModelDead("run".into()), true),
            (EncoderError::ModelUnavailable("model dead".into()), false),
            (EncoderError::TokenizerMismatch { expected: "a".into(), actual: "b".into() }, false),
            (EncoderError::LoadFailed("deadline exceeded".into()), false),
            (EncoderError::InferenceFailed("x".into()), false),
            (EncoderError::EngineRefused("x".into()), false),
        ];
        for (error, fatal) in rows {
            assert_eq!(is_lane_fatal(&error), fatal, "{error:?}");
        }
    }
}
