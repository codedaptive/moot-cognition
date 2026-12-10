// The one place this build decides whether fact-extraction work runs or is
// owed: `factExtractionPermitted(for:)`. Every reader that prepares, counts
// or reports fact-extraction work asks it.

extension GeniusLocusKit {

    /// Whether fact extraction may run on this estate. False unless the
    /// actor's `factExtractionBuildPermit` is set, which no estate value can
    /// set, so a stored `"on"` (in `fact_extraction` or in
    /// `feature_preference.fact-extraction`) does not reopen it. With the
    /// permit set, the `feature_preference.fact-extraction` row decides.
    func factExtractionPermitted(for handle: EstateHandle) async throws -> Bool {
        guard factExtractionBuildPermit else { return false }
        return try await featurePreference(taskID: FactDerivationAdapter.taskID, for: handle).enabled
    }
}
