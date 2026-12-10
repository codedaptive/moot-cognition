// GeniusLocusKit+loadSpanEncoder.swift
//
// One span-encoder load for an estate's lane: the activation load and the
// bulk lanes' own load both go through it, so a lane-fatal load error turns
// the lane off the same way from either.

import Foundation
import CorpusKit
import CorpusKitProviders

extension GeniusLocusKit {

    /// Load `spec`'s span encoder on `unit` for `handle`, through `maker`
    /// when given (the test seam), else `SpanEncoderFactory` from
    /// `directory`. `nil` on failure: a lane-fatal error turns the lane off
    /// for the open read as `openGeneration`; any other error is logged and
    /// leaves the lane live, so a later request may load again.
    func loadSpanEncoder(
        for handle: EstateHandle, spec: EncoderModelSpec, unit: ComputePlacement.Unit, step: String,
        directory: URL?, batch: Int, openGeneration: UInt64?,
        maker: (@Sendable (EncoderModelSpec, ComputePlacement.Unit) async throws -> any SpanEncoder)?
    ) async -> (any SpanEncoder)? {
        do {
            if let maker { return try await maker(spec, unit) }
            guard let directory else { throw EncoderError.modelUnavailable("no model directory for \(spec.modelID)") }
            return try await SpanEncoderFactory.make(
                spec: spec, modelDirectory: directory, batchSize: batch,
                runtimeAccounting: runtimeAccountingContext, computeUnit: unit)
        } catch let error as EncoderError where SpanEncoderLaneFault.isLaneFatal(error) {
            turnSpanEncoderLaneOff(for: handle, openGeneration: openGeneration, spec: spec,
                                   cause: Self.spanEncoderLaneCause(step: step, error))
        } catch {
            Self.encoderLog.warning(
                "encoder: \(spec.modelID, privacy: .public) \(step, privacy: .public) on \(unit.rawValue, privacy: .public) unavailable (\(String(describing: error), privacy: .public)); a later request may load again (estate: \(handle.estateUUID, privacy: .public))"
            )
        }
        return nil
    }
}
