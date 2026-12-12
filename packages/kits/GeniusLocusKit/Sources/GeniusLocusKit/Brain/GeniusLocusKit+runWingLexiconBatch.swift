import CorpusKit
import CorpusKitProviders
import Foundation
import LocusKit
import PersistenceKit
import SubstrateTypes

extension GeniusLocusKit {
    /// The wing-lexicon duty batch: build the first wing the duty census
    /// counts owed (`dutyOwedScopes`) whose cohort is 3 to
    /// `wingLexiconBudget` sources, from one cohort read. A wing outside
    /// that range, or whose build is refused, stays owed and is set aside
    /// until the duty is counted fresh; a built wing leaves the census's list.
    /// Returns the wings built (0 or 1). A close, or a close and reopen,
    /// during the batch's awaits throws `estateNotOpen` before the next
    /// census write.
    func runWingLexiconBatch(_ handle: EstateHandle, now: Date) async throws -> Int {
        let openGeneration = derivedRebuildGenerations[handle] // read before any await
        for wingID in try await dutyOwedScopes(.wingLexicon, in: handle, now: now) {
            let eligible = try await wingLexiconEligible(handle, wingID: wingID, maxDocuments: wingLexiconBudget)
            let cohort = try await wingLexiconDocuments(handle, eligible)
            guard (3...wingLexiconBudget).contains(cohort.count) else {
                guard isStillOpen(handle, since: openGeneration) else {
                    throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID)
                }
                dutyScopeRefused(.wingLexicon, scope: wingID, in: handle)
                continue
            }
            let report = try await buildWingLexicon(handle, wingID: wingID, cohort: cohort,
                membership: wingLexiconMembership(eligible), now: now, maxDocuments: wingLexiconBudget)
            guard isStillOpen(handle, since: openGeneration) else {
                throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID)
            }
            if report.completed {
                dutyScopePaid(.wingLexicon, scope: wingID, in: handle)
                return 1
            }
            dutyScopeRefused(.wingLexicon, scope: wingID, in: handle)
        }
        return 0
    }
}
