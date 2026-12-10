// GeniusLocusKit+registerSpanEncoder.swift
//
// Registers and reads an estate's span encoder (encoder activation: GeniusLocusKit+EncoderActivation.swift).

import Foundation
import MootProductIdentity
import OSLog
import CorpusKit
import LocusKit
import CorpusKitProviders

public extension GeniusLocusKit {

    // MARK: - Registry

    /// Register a `SpanEncoder` for `handle` so the recall rerank stage and
    /// the `spanEncode` duty read the same instance. Re-registering replaces
    /// the entry; `close(_:)` drops it. The encoder is registered as given:
    /// `activateSpanEncoder` registers its load watched for lane-fatal
    /// errors, and `turnSpanEncoderLaneOff` replaces the entry with the
    /// dead-lane marker. Once the encoder is stored this marks the
    /// `spanEncode` duty's census dirty, so the duty pays the debt the new
    /// encoder can serve. While the lane is dead for this open this does
    /// nothing (no write, no recall-generation bump, no census mark): only a
    /// reopen brings the lane back.
    func registerSpanEncoder(_ encoder: any SpanEncoder, for handle: EstateHandle) {
        guard spanEncoderLaneDeadCause(for: handle) == nil else { return }
        // A recall's cached fetch never outlives this change.
        bumpRecallGeneration(handle)
        spanEncoders[handle] = encoder
        dutyBatchRan(.spanEncode, in: handle)
    }

    /// The `SpanEncoder` registered for `handle`, or `nil` when the estate
    /// was not provisioned with `"encoder"` or activation failed (see the
    /// failure contract in the header of GeniusLocusKit+EncoderActivation.swift). This is the recall lane's
    /// encoder, on `encoder.compute_unit`. While the lane is off for this
    /// open it is the `DeadSpanEncoderLane` marker, never `nil`, so the
    /// retries that activate on `nil` never load beside a stuck call.
    func registeredSpanEncoder(for handle: EstateHandle) -> (any SpanEncoder)? {
        spanEncoders[handle]
    }
}
