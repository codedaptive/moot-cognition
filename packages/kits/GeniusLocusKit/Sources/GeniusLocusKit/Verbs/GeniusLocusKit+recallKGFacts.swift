import Foundation
import MootProductIdentity
import IntellectusLib
import OSLog
import CryptoKit
import CorpusKit
import EngramLib
import FactExtractionKit
import LocusKit
import PersistenceKit
import SynapseKit
import SubstrateTypes

public extension GeniusLocusKit {
    // MARK: - recallKGFacts

    /// Recall all active kg-fact rows from the estate addressed by `handle`.
    ///
    /// Returns the kg-facts whose typed state is in declared Cluster A —
    /// active, pending, contested or accepted —
    /// ordered by `filedAt` ascending. Delegates to `Estate.allKGFacts`.
    ///
    /// - Throws: `GeniusLocusKitError.estateNotOpen` if `handle` is stale.
    func recallKGFacts(_ handle: EstateHandle) async throws -> [KGFact] {
        let estate = try estate(for: handle)
        return try await estate.allKGFacts()
    }
}
