// GeniusLocusKit+SpanEncoderForLane.swift
//
// The span encoder a lane uses for an estate, with the bulk lanes' own load
// waited on through a `BulkEncoderWait` and handed out watched. The public
// `spanEncoder(for:lane:)` (GeniusLocusKit+spanEncoder.swift) calls this with
// `BulkEncoderWait.live`.

import Foundation
import CorpusKit
import OSLog

extension GeniusLocusKit {

    /// `spanEncoder(for:lane:)` with the bulk load waited on through `wait`
    /// (`joinBulkSpanEncoderLoad`). The bulk lanes' own encoder is loaded
    /// watched (`watchedSpanEncoder`) for the open the load began in, so the
    /// bulk slot and every bulk request hold the watch. Internal so the wait
    /// stays out of the public surface; tests pass a gated wait.
    internal func spanEncoder(
        for handle: EstateHandle, lane: EncoderLane, wait: BulkEncoderWait
    ) async -> (any SpanEncoder)? {
        guard let recall = spanEncoders[handle], !(recall is DeadSpanEncoderLane) else { return nil }
        guard lane == .bulk, !encoderComputeUnits.sharesOneEncoder else { return recall }
        let spec = recall.spec
        switch bulkSpanEncoders[handle] {
        case .loaded(let encoder)?: return encoder
        case .loading(let task)?: return await joinBulkSpanEncoderLoad(task, spec: spec, for: handle, wait: wait)
        case nil: break
        }
        let unit = encoderComputeUnits.unit(for: .bulk), maker = testBulkSpanEncoderMaker
        let directory = modelDirectoryResolver.encoderModelDirectory(for: spec.modelID)
        guard maker != nil || directory != nil else {
            Self.encoderLog.warning(
                "encoder: \(spec.modelID, privacy: .public) bulk lane on \(unit.rawValue, privacy: .public) unavailable (no model directory) (estate: \(handle.estateUUID, privacy: .public))"
            )
            return nil
        }
        // The open this load belongs to: a lane-fatal load error turns off this open's lane only.
        let openGeneration = derivedRebuildGenerations[handle]
        // The slot is set before the first suspension, so a second bulk request joins this load.
        let task = Task<(any SpanEncoder)?, Never> {
            let batch = await self.provisionedEncoderBatch(for: handle)
            // The lane can go off, or the open change, during the batch read: no second load beside a dead lane.
            guard self.isSameOpen(handle, openGeneration), self.spanEncoderLaneDeadCause(for: handle) == nil
            else { return nil }
            guard let encoder = await self.loadSpanEncoder(
                for: handle, spec: spec, unit: unit, step: "bulk lane load", directory: directory,
                batch: batch, openGeneration: openGeneration, maker: maker) else { return nil }
            let placement = await encoder.computePlacement()?.description ?? "default"
            Self.encoderLog.notice(
                "encoder: \(spec.modelID, privacy: .public) bulk lane requested \(unit.rawValue, privacy: .public), loaded on \(placement, privacy: .public) (estate: \(handle.estateUUID, privacy: .public))"
            )
            return self.watchedSpanEncoder(encoder, for: handle, openGeneration: openGeneration)
        }
        bulkSpanEncoders[handle] = .loading(task)
        return await joinBulkSpanEncoderLoad(task, spec: spec, for: handle, wait: wait)
    }
}
