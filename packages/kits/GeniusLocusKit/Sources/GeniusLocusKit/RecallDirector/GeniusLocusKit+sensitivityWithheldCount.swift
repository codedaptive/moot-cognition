import CorpusKit
import CorpusKitWholeRecordDense
import EngramLib
import Foundation
import MootProductIdentity
import OSLog
import LocusKit
import SubstrateML
import SynapseKit

public extension GeniusLocusKit {
    /// Counts sensitivity-default exclusions over LocusKit's persisted candidate
    /// set for callers that supply an already-bounded candidate collection.
    func sensitivityWithheldCount(
        for frame: RecallFrame,
        handle: EstateHandle,
        candidates: [Drawer]
    ) async -> Int {
        do {
            let store = try await ensureKGStore(for: handle)
            let nodeNames = try await store.resolveNodeNames(
                parentNodeIds: Array(Set(candidates.map(\.parentNodeId))))
            let evaluation = try await BitmapEvaluator.evaluateResult(
                frame: frame, drawers: candidates, store: store, nodeNames: nodeNames
            )
            return evaluation.withheldBySensitivity
        } catch {
            return 0
        }
    }
}
