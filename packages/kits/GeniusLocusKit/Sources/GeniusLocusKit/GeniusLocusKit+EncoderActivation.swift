// GeniusLocusKit+EncoderActivation.swift
//
// The `"encoder"` value of the `embedding_provider` manifest key: how the
// estate lifecycle turns the active `encoder_models` row into a
// `SpanEncoder`, where the recall rerank stage and the `spanEncode` duty
// fetch it, and the two companion manifest keys (`encoder_head`,
// `encoder_batch`).
//
// The encoder is a rerank stage over the lexical head, not an ensemble
// member: provisioning `"encoder"` leaves the Corpus ensemble exactly as
// configured and registers the encoder beside the VectorStore instead.
//
// Seeding: when the manifest names the encoder and the registry holds no
// active row, the activation at estate open (provision and serve,
// `seedIfAbsent: true`) seeds the bundled arctic-embed-s-w60 row before
// loading it (ruling 2026-09-04: upgrade never creates content; seeding
// belongs to provision and serve). The activation retries the span-encode
// duty and the fact-vector pass make never seed. The upgrade backfill also
// seeds, through `seedDefaultEncoderModel(in:)`, and the activation through
// `seedDefaultEncoderModelIfAbsent(for:)`; both build the row with
// `defaultEncoderModelRow(isActive:)`, keeping one construction site for the
// seed row in GeniusLocusKit+DefaultEncoderRow.swift. Consumers: the GLK
// activation path (at open) and the `mootx01 upgrade` backfill (also behind
// `--backfill-only`).
//
// One encoder, no substitute (ruling 2026-09-28): the span encoder is built
// only from the active `encoder_models` row. A registry with no active row,
// or one that cannot be read, turns the encoder lane OFF for the estate: no
// encoder is registered, nothing is encoded under any model, drawers and
// facts stay owed, one OSLog line per open names the reason, and the
// `span_encode` / `facts.vectors` drain lanes report `encoder off: ...`.
//
// Failure contract: a missing model directory, a vocabulary hash mismatch
// or a load failure leaves nothing registered, writes one OSLog line per
// attempt (no once-per-open guard; the duty and fact-vector retries each
// log again) on the `GeniusLocusKit` category, and raises nothing to the
// caller. A later request may load again, unless the lane is turned off. Recall then runs lexical-only. A seed failure is
// also logged once; activation reads the registry as it stands.
//
// Dead lane: CorpusKit's `EncoderError.deadlineExceeded` (a call overran
// its bound and is left running) or `EncoderError.modelDead` (the model is
// dead for good), from a load, a bulk load or an encoding, or a bulk load
// that overran its wait (`BulkEncoderWait`), turns the encoder lane OFF for the
// rest of the open (GeniusLocusKit+turnSpanEncoderLaneOff.swift): the registry
// holds a `DeadSpanEncoderLane` marker, the rerank stage and the bulk
// encoder are dropped, recall runs lexical-only, nothing loads until the
// estate reopens, one OSLog line names the model and the cause, and the
// `span_encode` / `facts.vectors` drain lanes report `encoder off: <cause>`.
// Close drops the marker with the open; the next open loads a new model.
//
// The registry, the manifest keys, the resolvers and the seed row each sit in
// their own file beside this one; this file holds the activation entry point
// and the lane-off log.

import Foundation
import CorpusKit
import LocusKit
import CorpusKitProviders

public extension GeniusLocusKit {

    /// Build and register the span encoder for `handle` from the active
    /// registry row, applying the failure contract: nil encoder + one log
    /// line on any failure (a lane-fatal load error registers the dead-lane
    /// marker instead, see below), no throw.
    ///
    /// `seedIfAbsent` names who is calling. `true` is the estate open
    /// (provision and serve, through `wireSubstores`): the one place the
    /// bundled row is seeded when the registry holds no active row, and the
    /// seed is recorded in the registry. `false` is every other caller: a
    /// frozen open, which never mutates the estate, and the retries the
    /// span-encode duty and the fact-vector pass make while no encoder is
    /// registered, which read the record as it stands.
    ///
    /// Lane off: when the registry holds no active row, or the record
    /// cannot be read (including a handle no longer in the registry), no encoder
    /// is registered and nothing is encoded under any model. Only one encoder
    /// is ever on and there is no substitute for the recorded one. For an
    /// open handle the lane-off line is written once per open
    /// (`encoderLaneOffLogged`, cleared on close) and the drain status
    /// reports the lane as off; a handle no longer in the registry (closed
    /// or mid-close) is not recorded, so the once-set never holds a closed
    /// handle.
    ///
    /// Dead lane: while the lane is off for this open (`DeadSpanEncoderLane`
    /// registered) this returns at once, with no record read, no directory
    /// probe, no load and no log. A load that fails with a lane-fatal error
    /// (`SpanEncoderLaneFault`) turns the lane off; any other load failure
    /// leaves nothing registered, so a later retry loads again. A loaded
    /// encoder is registered, and serves the rerank stage, watched
    /// (`watchedSpanEncoder`): a lane-fatal error from its encodings turns
    /// this open's lane off. A load that finishes after the estate closed
    /// (or closed and reopened) registers nothing. The body is in
    /// GeniusLocusKit+ActivateSpanEncoder.swift.
    func activateSpanEncoder(for handle: EstateHandle, seedIfAbsent: Bool) async {
        await activateSpanEncoder(for: handle, seedIfAbsent: seedIfAbsent, encoderMaker: nil)
    }

    /// One lane-off line per handle per open: the duty and the fact-vector
    /// pass retry activation every cycle while no encoder is registered, and
    /// each retry that finds no record lands here. Cleared on close.
    ///
    /// Records only while `openGeneration`, read by the caller before its
    /// encoder-record read, is still the handle's open (`isStillOpen`). An
    /// activation suspends in that read, and `close`, or a close and reopen,
    /// can run during the suspension. `close` drops the registry entry before
    /// it removes the handle from this set (an await lies between the two),
    /// so this check guarantees: once `close` has dropped the registry entry
    /// a read begun before it records nothing, for that open or a later one,
    /// and a handle recorded before that is removed by it. The once-set never
    /// holds a handle whose close has finished.
    internal func logEncoderLaneOff(_ handle: EstateHandle, since openGeneration: UInt64?, reason: String) {
        guard isStillOpen(handle, since: openGeneration) else { return }
        guard encoderLaneOffLogged.insert(handle).inserted else { return }
        GLKLog.kit.warning(
            "encoder: lane off, \(reason, privacy: .public); no span encoder registered and nothing encoded (estate: \(handle.estateUUID, privacy: .public))"
        )
    }
}
