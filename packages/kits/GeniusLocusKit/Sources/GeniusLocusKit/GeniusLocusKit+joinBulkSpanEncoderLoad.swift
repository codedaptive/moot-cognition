// GeniusLocusKit+joinBulkSpanEncoderLoad.swift
//
// Every request for the bulk lanes' own encoder joins the one load held in
// the bulk slot, bounded by a `BulkEncoderWait`.

import CorpusKit

extension GeniusLocusKit {

    /// Wait for the bulk lanes' load `task` of `spec` within `wait`'s bound.
    /// A load that finished fills the bulk slot it still holds and returns
    /// its encoder (`nil` once the lane is off, or when the open that
    /// started the wait is gone: a close or a reopen). An overrun turns the lane
    /// off and returns `nil`, leaving the load running: it cannot be
    /// stopped, and nothing loads beside it. A cancelled wait returns `nil`
    /// and leaves the lane and the slot as they are.
    func joinBulkSpanEncoderLoad(
        _ task: Task<(any SpanEncoder)?, Never>, spec: EncoderModelSpec, for handle: EstateHandle,
        wait: BulkEncoderWait
    ) async -> (any SpanEncoder)? {
        let openGeneration = derivedRebuildGenerations[handle]
        switch await wait.outcome(of: task) {
        case .finished(let encoder):
            guard isSameOpen(handle, openGeneration), spanEncoderLaneDeadCause(for: handle) == nil else {
                return nil
            }
            // Only this load's slot is replaced: a close or release meanwhile left another value, or none.
            if case .loading(let current)? = bulkSpanEncoders[handle], current == task {
                bulkSpanEncoders[handle] = encoder.map { .loaded($0) }
            }
            return encoder
        case .overran:
            turnSpanEncoderLaneOff(
                for: handle, openGeneration: openGeneration, spec: spec,
                cause: "bulk load on \(encoderComputeUnits.bulk.rawValue) did not finish within \(wait.bound)")
            return nil
        case .cancelled:
            return nil
        }
    }
}
