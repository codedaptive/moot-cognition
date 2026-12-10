import CryptoKit
import FactExtractionKit
import Foundation
import LocusKit
import SubstrateKernel

public extension GeniusLocusKit {
    /// Each invocation pays at most one source-exact chunk per selected memory.
    /// Queue checkpoints make both this compatibility entry and the duty resumable.
    func runFactExtractionBatch(
        _ handle: EstateHandle, limit: Int = 16, now: Date, executionRequest: LocalExecutionRequest = .backgroundBatch
    ) async throws -> FactExtractionBatchResult {
        guard let work = try await prepareFactExtractionBatch(handle, limit: limit, now: now, executionRequest: executionRequest) else {
            return FactExtractionBatchResult(completedSources: 0, factsFiled: 0,
                candidatesRejected: 0, skippedSources: 0, failedSources: 0)
        }
        let result = try await work.run()
        // Published facts owe their two span vectors and are not in the audit
        // log: the span-encode census takes its next count fresh.
        if result.factsFiled > 0 { dutyBatchRan(.spanEncode, in: handle) }
        return result
    }
}
