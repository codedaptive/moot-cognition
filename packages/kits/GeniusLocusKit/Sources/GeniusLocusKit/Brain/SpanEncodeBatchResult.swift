import Foundation
import MootProductIdentity
import CorpusKit
import LocusKit
import OSLog
import SubstrateKernel
import SynapseKit

// MARK: - SpanEncodeBatchResult

/// Outcome of one `SpanEncodeDuty.encodeBatch` invocation.
///
/// Three counters: encoded (span rows written, bit 27 set), skipped (empty
/// content, or the drawer was erased or rewritten between the pending read
/// and the span write — the liveness recheck), failed (error, bit 27 stays
/// clear for retry on the next pump).
public struct SpanEncodeBatchResult: Sendable, Equatable {
    public let encoded: Int
    public let skipped: Int
    public let failed: Int

    public let encodedSourceIDs: [String]

    public init(encoded: Int, skipped: Int, failed: Int, encodedSourceIDs: [String] = []) {
        self.encodedSourceIDs = encodedSourceIDs
        self.encoded = encoded; self.skipped = skipped; self.failed = failed
    }
}
