// GeniusLocusKit+setTestBulkSpanEncoderMaker.swift
//
// The test seam that builds the bulk lanes' span encoder.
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

    func setTestBulkSpanEncoderMaker(
        _ maker: (@Sendable (EncoderModelSpec, ComputePlacement.Unit) async throws -> any SpanEncoder)?
    ) {
        testBulkSpanEncoderMaker = maker
    }
}
