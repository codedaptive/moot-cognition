// RecipeEstateReadsFake.swift
//
// A scriptable `RecipeEstateReads`: its scripts and call record. The verbs are
// the RecipeEstateReadsFake+Recall, +Signals, +Facts and +Hydration extensions.

import Foundation
@testable import GeniusLocusKit
import LocusKit
import SubstrateML
import SubstrateTypes
@testable import CognitionKit

actor RecipeEstateReadsFake: RecipeEstateReads {
    var calls: [String] = []

    var recallFrame: (@Sendable (EstateHandle, LocusKit.RecallFrame) async throws -> [Drawer])?
    var tunnelRead: (@Sendable (EstateHandle, String, Bool) async throws -> [Tunnel])?
    var nodeNames: (@Sendable (EstateHandle, [String]) async throws -> [String: (wing: String, room: String)])?
    var apriori: (@Sendable (EstateHandle, AprioriThresholds) async throws -> [AprioriRule])?
    var fingerprints: (@Sendable (EstateHandle, ClosedRange<Date>) async throws -> [Fingerprint256])?
    var bitSeries: (@Sendable (EstateHandle, Int, Int, Int, Date) async throws -> [Bool])?
    var lagPairs: (@Sendable (EstateHandle, ClosedRange<Date>, [Int], Set<String>?) async throws -> [TemporalAuditEntry])?
    var windowIDs: (@Sendable (EstateHandle, ClosedRange<Date>) async throws -> Set<String>)?
    var drawers: (@Sendable (EstateHandle, HydrationLevel, Int?) async throws -> [Drawer])?
    var calibration: (@Sendable (EstateHandle, String) async throws -> MatrixCalibrationCurve?)?
    var recallRequest: (@Sendable (EstateHandle, GLKRecallRequest) async throws -> GLKRecallResult)?
    var signal: (@Sendable (EstateHandle, SignalReadRequest) async throws -> SignalReadResult)?
    var similar: (@Sendable (EstateHandle, String, Int, LocusKit.Filter) async throws -> [RecallHit])?
    var active: (@Sendable (EstateHandle, Set<TunnelKind>, [String], TunnelReadDirection) async throws -> [Tunnel])?
    var nearest: (@Sendable (EstateHandle, FactProbe, Int) async throws -> [FactVectorMatch])?
    var matching: (@Sendable (EstateHandle, String, Int) async throws -> [FactLexicalMatch])?
    var memories: (@Sendable (EstateHandle, [String], Int) async throws -> [String: [FactMemoryMatch]])?
    var tuning: (@Sendable (EstateHandle) async throws -> RecallTuningManifest)?
    var bodies: (@Sendable (EstateHandle, [String]) async throws -> [String: String])?
    var frameHydration: (@Sendable (EstateHandle, [String], LocusKit.RecallFrame, HydrationLevel) async throws -> [Drawer])?
    var associations: (@Sendable (EstateHandle) async throws -> [LocusKit.Association])?
    var branches: (@Sendable (BranchID) async -> (any BranchHandle)?)?

    init(
        recallFrame: (@Sendable (EstateHandle, LocusKit.RecallFrame) async throws -> [Drawer])? = nil,
        recallTunnels: (@Sendable (EstateHandle, String, Bool) async throws -> [Tunnel])? = nil
    ) {
        self.recallFrame = recallFrame
        self.tunnelRead = recallTunnels
    }

    func scriptRecallFrame(_ f: @escaping @Sendable (EstateHandle, LocusKit.RecallFrame) async throws -> [Drawer]) { recallFrame = f }
    func scriptRecallTunnels(_ f: @escaping @Sendable (EstateHandle, String, Bool) async throws -> [Tunnel]) { tunnelRead = f }
    func scriptResolveNodeNames(_ f: @escaping @Sendable (EstateHandle, [String]) async throws -> [String: (wing: String, room: String)]) { nodeNames = f }
    func scriptMineAprioriRules(_ f: @escaping @Sendable (EstateHandle, AprioriThresholds) async throws -> [AprioriRule]) { apriori = f }
    func scriptGlkFingerprintsCaptured(_ f: @escaping @Sendable (EstateHandle, ClosedRange<Date>) async throws -> [Fingerprint256]) { fingerprints = f }
    func scriptGlkFingerprintBitSeries(_ f: @escaping @Sendable (EstateHandle, Int, Int, Int, Date) async throws -> [Bool]) { bitSeries = f }
    func scriptGlkEventLagPairs(_ f: @escaping @Sendable (EstateHandle, ClosedRange<Date>, [Int], Set<String>?) async throws -> [TemporalAuditEntry]) { lagPairs = f }
    func scriptGlkDrawerIDsForEventTimeWindow(_ f: @escaping @Sendable (EstateHandle, ClosedRange<Date>) async throws -> Set<String>) { windowIDs = f }
    func scriptAllDrawers(_ f: @escaping @Sendable (EstateHandle, HydrationLevel, Int?) async throws -> [Drawer]) { drawers = f }
    func scriptGlkCalibrationCurve(_ f: @escaping @Sendable (EstateHandle, String) async throws -> MatrixCalibrationCurve?) { calibration = f }
    func scriptRecallRequest(_ f: @escaping @Sendable (EstateHandle, GLKRecallRequest) async throws -> GLKRecallResult) { recallRequest = f }
    func scriptQuerySignal(_ f: @escaping @Sendable (EstateHandle, SignalReadRequest) async throws -> SignalReadResult) { signal = f }
    func scriptSimilarRecall(_ f: @escaping @Sendable (EstateHandle, String, Int, LocusKit.Filter) async throws -> [RecallHit]) { similar = f }
    func scriptActiveTunnels(_ f: @escaping @Sendable (EstateHandle, Set<TunnelKind>, [String], TunnelReadDirection) async throws -> [Tunnel]) { active = f }
    func scriptFactsNearest(_ f: @escaping @Sendable (EstateHandle, FactProbe, Int) async throws -> [FactVectorMatch]) { nearest = f }
    func scriptFactsMatchingText(_ f: @escaping @Sendable (EstateHandle, String, Int) async throws -> [FactLexicalMatch]) { matching = f }
    func scriptMemoriesForFacts(_ f: @escaping @Sendable (EstateHandle, [String], Int) async throws -> [String: [FactMemoryMatch]]) { memories = f }
    func scriptProvisionedRecallTuning(_ f: @escaping @Sendable (EstateHandle) async throws -> RecallTuningManifest) { tuning = f }
    func scriptHydrate(_ f: @escaping @Sendable (EstateHandle, [String]) async throws -> [String: String]) { bodies = f }
    func scriptHydrateMatchingFrame(_ f: @escaping @Sendable (EstateHandle, [String], LocusKit.RecallFrame, HydrationLevel) async throws -> [Drawer]) { frameHydration = f }
    func scriptRecallAssociations(_ f: @escaping @Sendable (EstateHandle) async throws -> [LocusKit.Association]) { associations = f }
    func scriptBranchHandle(_ f: @escaping @Sendable (BranchID) async -> (any BranchHandle)?) { branches = f }
}
