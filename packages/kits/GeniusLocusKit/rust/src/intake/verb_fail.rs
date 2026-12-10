// intake/verb_fail.rs — wraps an intake failure reason in the verb-dispatch
// error domain.

use crate::coordinator::VerbDispatchError;

/// Wrap an intake failure reason in the verb-dispatch error domain. The intake
/// composition is a write-verb surface, so failures surface as
/// `VerbError::UnderlyingEstateFailure` under the `capture` verb.
pub(super) fn verb_fail(reason: String) -> VerbDispatchError {
    VerbDispatchError::Verb(crate::verbs::lexicon::VerbError::UnderlyingEstateFailure {
        verb: "capture".to_string(),
        reason,
    })
}
