import Foundation
import MootProductIdentity
import SubstrateTypes
import OSLog
import LocusKit
import PersistenceKit
import PersistenceKitInMemory

extension EstateBranch {
    /// Compare the current branch state to the parent.
    ///
    /// `newInBranch` = current branch IDs not in `snapshotIDs` (added
    /// after derivation). `withdrawnInBranch` = `snapshotIDs` entries
    /// absent from the current branch set (removed after derivation).
    /// `modifiedInBranch` is always empty; content-hash comparison is not implemented.
    func compareToParent(over interval: DateInterval) async throws -> DifferentialReport {
        // `interval` is stored as metadata in the report (period field) and
        // does not filter recall results: filtering by capture date
        // needs RecallFrame date-range support, which is not implemented.
        // Callers get the full diff regardless of interval width; the period
        // label lets consumers correlate which window the report describes.
        let frame = RecallFrame(
            filterChain: [.unconfirmed],
            hydrationLevel: .structured,
            ordering: .byEventTimeDesc
        )
        let currentRows = try await recall(frame)
        let currentIDs = Set(currentRows.map(\.id))

        let newIDs = currentIDs.subtracting(snapshotIDs)
        let withdrawnIDs = snapshotIDs.subtracting(currentIDs)

        return DifferentialReport(
            newInBranch: Array(newIDs),
            modifiedInBranch: [],
            withdrawnInBranch: Array(withdrawnIDs),
            period: interval
        )
    }
}
