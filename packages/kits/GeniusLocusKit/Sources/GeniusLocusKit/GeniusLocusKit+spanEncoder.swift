// GeniusLocusKit+spanEncoder.swift
//
// The span encoder a lane uses (encoder activation: GeniusLocusKit+EncoderActivation.swift).

import Foundation
import MootProductIdentity
import OSLog
import CorpusKit
import LocusKit
import CorpusKitProviders

public extension GeniusLocusKit {

    /// The span encoder `lane` uses for `handle`: the registered (recall)
    /// encoder, which the bulk lanes share while `encoder.bulk_compute_unit`
    /// equals `encoder.compute_unit`. When an operator set a different bulk
    /// unit, the bulk lanes get their own encoder of the same model on that
    /// unit, built on the first bulk request (a concurrent request joins the
    /// same load) and held until `releaseBulkSpanEncoder(for:)` or close.
    /// That encoder is handed out watched (`watchedSpanEncoder`), so a
    /// lane-fatal error from its encodings turns the lane off. Every bulk
    /// request waits for that load at most 1200 s (`BulkEncoderWait.live`,
    /// timed by a Dispatch timer): an overrun turns the lane off. A bulk load
    /// that fails with a lane-fatal error turns the lane off; any other
    /// failure returns `nil`, is logged, and is not cached, so the next cycle
    /// tries again. `nil` for both lanes when no recall encoder is registered
    /// or the lane is off for this open (`DeadSpanEncoderLane`).
    func spanEncoder(for handle: EstateHandle, lane: EncoderLane) async -> (any SpanEncoder)? {
        await spanEncoder(for: handle, lane: lane, wait: .live)
    }
}
