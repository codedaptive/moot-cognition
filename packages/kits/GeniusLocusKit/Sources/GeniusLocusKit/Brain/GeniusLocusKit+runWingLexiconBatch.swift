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
    /// Returns the wings built (0 or 1).
    func runWingLexiconBatch(_ handle: EstateHandle, now: Date) async throws -> Int {
        for wingID in try await dutyOwedScopes(.wingLexicon, in: handle, now: now) {
            let eligible = try await wingLexiconEligible(handle, wingID: wingID, maxDocuments: wingLexiconBudget)
            let cohort = try await wingLexiconDocuments(handle, eligible)
            guard (3...wingLexiconBudget).contains(cohort.count) else {
                dutyScopeRefused(.wingLexicon, scope: wingID, in: handle)
                continue
            }
            let report = try await buildWingLexicon(handle, wingID: wingID, cohort: cohort,
                membership: wingLexiconMembership(eligible), now: now, maxDocuments: wingLexiconBudget)
            if report.completed {
                dutyScopePaid(.wingLexicon, scope: wingID, in: handle)
                return 1
            }
            dutyScopeRefused(.wingLexicon, scope: wingID, in: handle)
        }
        return 0
    }
}
