// The wing-lexicon budget test seam: lowers this coordinator's
// `wingLexiconBudget` so a small estate can cross the over-budget path that
// the default of 4,096 admitted sources makes too costly to reach in a test.

extension GeniusLocusKit {
    /// Test seam: sets this coordinator's wing-lexicon budget, the largest
    /// admitted cohort a wing lexicon is built for. Every wing-lexicon reader
    /// uses the value: the duty census, the duty batch, the import tail, the
    /// lexicon query and the lexicon signal read. Other coordinators keep the
    /// default `wingLexiconMaxDocuments`. AriaMcpKit tests reach it with
    /// `@testable import GeniusLocusKit`.
    ///
    /// - Precondition: `documents >= 3`; the duty builds a wing of 3 to the
    ///   budget sources, so a smaller budget leaves an empty range.
    func setWingLexiconBudgetForTests(_ documents: Int) {
        precondition(documents >= 3, "wing-lexicon budget must be at least 3 (the duty's range is 3...budget)")
        wingLexiconBudget = documents
    }
}
