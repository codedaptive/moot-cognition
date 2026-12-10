// GeniusLocusKit+releaseBulkSpanEncoder.swift
//
// Releases the bulk lanes' own span encoder (encoder activation: GeniusLocusKit+EncoderActivation.swift).

import Foundation
import MootProductIdentity
import OSLog
import CorpusKit
import LocusKit
import CorpusKitProviders

public extension GeniusLocusKit {

    /// Release the bulk lanes' own span encoder for `handle`, if one is held:
    /// its lane finished (the span-encode queue is empty, or the fact-vector
    /// pass ended), so the second program is not kept idle. A bulk lane
    /// still running holds its reference until it returns; the next bulk
    /// request builds it again.
    func releaseBulkSpanEncoder(for handle: EstateHandle) {
        guard bulkSpanEncoders.removeValue(forKey: handle) != nil else { return }
        Self.encoderLog.notice(
            "encoder: released the bulk-lane span encoder, its lane is idle (estate: \(handle.estateUUID, privacy: .public))"
        )
    }
}
