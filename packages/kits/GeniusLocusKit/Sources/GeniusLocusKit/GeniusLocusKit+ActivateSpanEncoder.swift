// GeniusLocusKit+ActivateSpanEncoder.swift
//
// The body of span-encoder activation: seed at open
// (`seedEncoderRowAtOpen(for:)`), read the active encoder_models row
// (`activationEncoderSpec(for:)`), probe the model directory, load, and
// register the loaded encoder watched for lane-fatal errors, with the rerank
// stage. The
// public `activateSpanEncoder(for:seedIfAbsent:)` (GeniusLocusKit+EncoderActivation.swift)
// calls this with no test seam; its doc comment carries the contract.

import Foundation
import CorpusKit
import CorpusKitProviders
import LocusKit
import OSLog

extension GeniusLocusKit {

    /// `activateSpanEncoder(for:seedIfAbsent:)` with a test seam: when
    /// `encoderMaker` is set, the encoder is built through it instead of
    /// `SpanEncoderFactory` (the directory probe still runs). Internal so the
    /// seam stays out of the public surface. The actor's own seams also
    /// reach this body: `testActiveEncoderModelRecord` (the registry read),
    /// `testEncoderBatchRead` (the manifest's `encoder_batch`) and
    /// `testEncoderEnvironment` (the thread setting's environment).
    internal func activateSpanEncoder(
        for handle: EstateHandle, seedIfAbsent: Bool,
        encoderMaker: (@Sendable (EncoderModelSpec, ComputePlacement.Unit) async throws -> any SpanEncoder)?
    ) async {
        guard spanEncoderLaneDeadCause(for: handle) == nil else { return }
        // The open this activation belongs to, read before the first await.
        let openGeneration = derivedRebuildGenerations[handle]
        // Seed before reading, at open only. The span rows are the
        // span-encode standing signal's work and drain in the background, so
        // the open stays fast.
        if seedIfAbsent { await seedEncoderRowAtOpen(for: handle) }
        guard let spec = await activationEncoderSpec(for: handle) else { return }
        guard let directory = modelDirectoryResolver.encoderModelDirectory(for: spec.modelID) else {
            Self.encoderLog.warning(
                "encoder: no model directory for \(spec.modelID, privacy: .public); recall runs lexical-only (estate: \(handle.estateUUID, privacy: .public))"
            )
            return
        }
        let batch = await provisionedEncoderBatch(for: handle)
        // The lane can go off, or the open change, during the batch read: no load starts then.
        guard activationOpenIsLive(handle, openGeneration) else { return }
        guard let loaded = await loadSpanEncoder(
            for: handle, spec: spec, unit: encoderComputeUnits.compute, step: "load", directory: directory,
            batch: batch, openGeneration: openGeneration, maker: encoderMaker) else { return }
        let encoder = watchedSpanEncoder(loaded, for: handle, openGeneration: openGeneration)
        let (threads, unit) = await activationPlacement(of: encoder)
        let head = await provisionedEncoderHead(for: handle)
        // The last await is above: from here to the end nothing suspends, so
        // the open checked here is the open registered into. A load that
        // finished after a close (or a close and reopen) registers nothing,
        // and a lane that went off while it ran stays off.
        guard activationOpenIsLive(handle, openGeneration) else { return }
        Self.encoderLog.notice(
            "encoder: \(spec.modelID, privacy: .public) batch \(batch, privacy: .public) threads \(threads, privacy: .public) unit \(unit, privacy: .public) (the thread setting is recorded, not applied) (estate: \(handle.estateUUID, privacy: .public))"
        )
        registerSpanEncoder(encoder, for: handle)
        // The recall stage reads spans from the estate's VectorStore under
        // the encoder's model id; without a registered store there is
        // nothing to rerank against, so only the duty-side encoder stays.
        if let store = vectorStores[handle] {
            registerSpanRerank(SpanEncoderQuerySeam(encoder: encoder),
                               spanVectors: SynapseSpanVectorReader(store: store),
                               head: head, for: handle)
        } else {
            Self.encoderLog.warning(
                "encoder: no vector store registered; span rerank stage not registered (estate: \(handle.estateUUID, privacy: .public))"
            )
        }
        Self.encoderLog.info(
            "encoder: activated \(spec.modelID, privacy: .public) on \(unit, privacy: .public) from \(directory.path, privacy: .public) (estate: \(handle.estateUUID, privacy: .public))"
        )
    }

    /// Whether the open `openGeneration` names is still `handle`'s open and
    /// its encoder lane is not off: activation loads and registers only then.
    private func activationOpenIsLive(_ handle: EstateHandle, _ openGeneration: UInt64?) -> Bool {
        isSameOpen(handle, openGeneration) && spanEncoderLaneDeadCause(for: handle) == nil
    }

    /// The thread setting and compute unit the activation line names. The
    /// thread setting is read and named, not applied: Core AI schedules the
    /// span encoder's work (`SpanEncoderThreads`). The unit the model was
    /// loaded for is printed so a fallback is never silent; an encoder with
    /// no unit choice prints `default`.
    private func activationPlacement(of encoder: any SpanEncoder) async -> (threads: String, unit: String) {
        let threads = SpanEncoderThreads.configured(
            environment: testEncoderEnvironment ?? ProcessInfo.processInfo.environment)
            .map(String.init) ?? "unset"
        return (threads, await encoder.computePlacement()?.description ?? "default")
    }
}
