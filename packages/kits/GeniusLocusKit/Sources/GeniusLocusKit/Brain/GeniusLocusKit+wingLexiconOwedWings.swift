import Foundation
import CorpusKitProviders
import LocusKit
import MootProductIdentity
import OSLog
import QueueKit
import SubstrateTypes

public extension GeniusLocusKit {
    /// Bounded source-cohort comparison is the import/mutation hook. Audit
    /// dirties the census; this scan marks changed generations unavailable and
    /// gives QueueKit one wing per batch. Missing wings with fewer than three
    /// live admissible sources are intentionally not scheduled.
    func wingLexiconOwedWings(_ handle: EstateHandle, now: Date) async throws -> [String] {
        guard let corpus = corpusKits[handle] else { return [] }
        let storage = await corpus.scopedLSAResources().storage
        let store = WingLexiconStore(storage: storage)
        var owed: [String] = []
        for wing in try await scopedLSAWings(handle) {
            let cohort = try await wingLexiconCohort(handle, wingID: wing.id, maxDocuments: wingLexiconBudget)
            let revision = wingLexiconRevision(cohort, wingID: wing.id)
            if try await !store.isCurrent(wingID: wing.id, membershipRevision: revision) {
                let reason = cohort.count < 3 ? "insufficientCohort"
                    : cohort.count > wingLexiconBudget ? "budgetExceeded" : "changedCohort"
                try await store.markDirty(wingID: wing.id, reason: reason, now: now)
                owed.append(wing.id)
            }
        }
        return owed
    }
}
