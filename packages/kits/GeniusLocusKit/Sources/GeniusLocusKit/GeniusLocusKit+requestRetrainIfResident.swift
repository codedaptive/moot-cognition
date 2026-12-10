// GeniusLocusKit+requestRetrainIfResident.swift
//
// An import tail's request for the basis retrain.
// Part of the GeniusLocusKit actor; its stored state is in GeniusLocusKit.swift.

import ConvergenceKit
import CorpusKit
import CorpusKitProviders
import FactExtractionKit
import LatticeLib
import Foundation
import MootProductIdentity
import OSLog
import LocusKit
import PersistenceKit
import QueueKit
import SubstrateML
import SubstrateTypes
import SynapseKit

extension GeniusLocusKit {

    /// An import tail's request for the basis retrain: on the resident the
    /// retrain-basis duty is queued for the resident's own worker; on a stdio
    /// serve nothing is queued and the caller asks through `mootx01 drain` or
    /// `moot_reindex`. Returns whether a duty was queued.
    @discardableResult
    public func requestRetrainIfResident(_ handle: EstateHandle, now: Date) async -> Bool {
        guard serveTransport(for: handle) == .resident else { return false }
        return (try? await enqueueDuty(.retrainBasis, in: handle, now: now)) ?? false
    }
}
