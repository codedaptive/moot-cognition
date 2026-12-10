import CorpusKitProviders
import Foundation
import GeniusLocusKit
import PersistenceKit

public extension GeniusLocusKit {
    func runWingLexiconMigration(handle: EstateHandle, now: Date) async throws {
        try await WingLexiconMigration.run(storage: try migrationStorage(for: handle), now: now)
    }
}
