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
    // MARK: - withdraw

    /// Withdraw a drawer in the estate addressed by `handle` — move its
    /// `State` axis to `.withdrawn`. The substrate writes a
    /// bitmap-audit row atomically with the UPDATE.
    func withdraw(_ handle: EstateHandle, _ frame: WithdrawFrame) async throws {
        try requireMounted(handle, verb: "withdraw")
        let estate = try estate(for: handle)
        let previous = try await estate.drawerById(rowID: frame.rowID)
        do {
            try await estate.withdraw(rowID: frame.rowID, reason: frame.reason)
            let current = try await estate.drawerById(rowID: frame.rowID)
            try await foldDerivedSourceMutation(handle, previous: previous, current: current, now: Date())
        } catch {
            throw remap(verb: "withdraw", estateID: handle.estateUUID.uuidString, error: error)
        }
    }
}
