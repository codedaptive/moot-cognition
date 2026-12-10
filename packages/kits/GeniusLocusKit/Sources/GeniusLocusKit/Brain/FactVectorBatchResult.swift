import Foundation
import MootProductIdentity
import CorpusKit
import LocusKit
import OSLog
import SubstrateKernel
import SubstrateTypes
import SynapseKit

/// Outcome of one fact batch of the span-encode duty.
struct FactVectorBatchResult: Sendable, Equatable {
    /// Facts whose two rows were written and whose bit 14 was set.
    let encoded: Int
    /// Retired facts whose rows were deleted and whose bit 14 was cleared.
    let reclaimed: Int
    /// Facts that failed to encode or write (bit stays clear, retried by a
    /// later batch) plus retired facts whose delete failed (bit stays set).
    let failed: Int
}
