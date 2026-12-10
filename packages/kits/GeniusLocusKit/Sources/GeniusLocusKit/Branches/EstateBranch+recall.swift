import Foundation
import MootProductIdentity
import SubstrateTypes
import OSLog
import LocusKit
import PersistenceKit
import PersistenceKitInMemory

extension EstateBranch {
    func recall(_ frame: RecallFrame) async throws -> [Drawer] {
        let stream = await branchEstate.recall(frame)
        var rows: [Drawer] = []
        for await page in stream {
            rows.append(contentsOf: page.rows)
        }
        return rows
    }
}
