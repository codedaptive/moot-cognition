import Foundation
import os
import CorpusKit
import MootProductIdentity
import LocusKit
import QueueKit

public extension GeniusLocusKit {

    /// All non-tombstoned tunnels across all wings of the addressed estate.
    ///
    /// The dreaming daemon calls this in step 5 to build the tunnel-key
    /// set used for duplicate suppression — a candidate whose drawer pair
    /// is already linked by a Tunnel is dropped before scoring. Delegates
    /// to `Estate.allTunnels()`.
    ///
    /// - Throws: `GeniusLocusKitError.estateNotOpen` if the handle is stale.
    func allTunnels(in handle: EstateHandle) async throws -> [Tunnel] {
        let estate = try estate(for: handle)
        return try await estate.allTunnels()
    }
}
