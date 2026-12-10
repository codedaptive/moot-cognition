// GeniusLocusKit+turnSpanEncoderLaneOff.swift
//
// The dead span-encoder lane. A lane-fatal error (SpanEncoderLaneFault: a
// CorpusKit call overran its bound, or the model is dead) from a load, a
// bulk load, the duty, the fact-vector paths or a recall query turns the
// estate's span-encoder lane off for the rest of the open: the registry
// holds a `DeadSpanEncoderLane` marker, the rerank stage and the bulk
// encoder are dropped, recall runs lexical-only and nothing loads again
// beside the stuck call. Close drops the marker with the rest of
// `spanEncoders`, so the next open loads a new live model.

import CorpusKit

extension GeniusLocusKit {

    /// Turn the span-encoder lane of `handle` off for the rest of the open
    /// whose generation was read as `openGeneration`: register the dead-lane
    /// marker for `spec` and `cause`, drop the rerank stage and the bulk
    /// lanes' encoder, and write one warning. Does nothing for a closed
    /// handle, for a later open of the same handle (a stale report), or when
    /// the lane is already off.
    func turnSpanEncoderLaneOff(
        for handle: EstateHandle, openGeneration: UInt64?, spec: EncoderModelSpec, cause: String
    ) {
        guard storages[handle] != nil, isSameOpen(handle, openGeneration),
              spanEncoderLaneDeadCause(for: handle) == nil else { return }
        spanEncoders[handle] = DeadSpanEncoderLane(spec: spec, cause: cause)
        spanRerankSources[handle] = nil
        bulkSpanEncoders[handle] = nil
        // A recall's cached fetch never outlives this change.
        bumpRecallGeneration(handle)
        Self.encoderLog.warning(
            "encoder: \(spec.modelID, privacy: .public) lane off, \(cause, privacy: .public); recall runs lexical-only until the estate reopens (estate: \(handle.estateUUID, privacy: .public))"
        )
    }
}
