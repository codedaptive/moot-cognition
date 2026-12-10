import Foundation
import os
import CorpusKit
import MootProductIdentity
import LocusKit
import QueueKit

/// Dreaming substrate reads — the three estate-handle-scoped reads the
/// dreaming daemon's substrate reader seam performs (NEURONKIT_SPEC § 3.1
/// steps 1, 2, 5). They follow the same B-1 pattern as `recallTunnels`:
/// GLK resolves the handle, delegates to LocusKit.Estate, returns the
/// result. NeuronKit's `EstateDreamingReader` calls these through the
/// public GeniusLocusKit surface rather than reaching LocusKit directly.
public extension GeniusLocusKit {

    /// Recall-trace rows whose `recalledAt` falls in `[since, now]`.
    ///
    /// The dreaming daemon calls this in step 1 to build its reward map:
    /// rows in the window are scored through the `RewardSource` seam and
    /// accumulated per drawer target. `since` is `now − tickInterval`;
    /// `now` is the deterministic clock the caller supplies.
    ///
    /// - Throws: `GeniusLocusKitError.estateNotOpen` if the handle is stale.
    func recentRecallTraces(
        in handle: EstateHandle,
        since: Date,
        now: Date
    ) async throws -> [RecallTraceItem] {
        let estate = try estate(for: handle)
        return try await estate.recentRecallTraces(since: since, now: now)
    }
}
