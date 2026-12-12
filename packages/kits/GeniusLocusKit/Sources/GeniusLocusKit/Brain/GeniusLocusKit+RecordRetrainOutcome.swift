// The outcome of a basis retrain, recorded on the estate's open state and its
// duty census (DutyCensus.swift). Twin of Rust `record_retrain_outcome`.

extension GeniusLocusKit {
    /// Records how the basis retrain on `handle` ended. The census cursor
    /// `basisRetrainBegan(_:)` took is dropped on every call. For a handle in
    /// the registry, `completed` is recorded on `lastReindexCompleted[handle]`,
    /// which the resident's `enqueueOwedDuties` reads. A handle not in the
    /// registry (closed while the retrain ran) records no outcome and changes
    /// no census, so neither is created for an estate that is gone. A caller
    /// that awaited before recording checks the open itself (`reindexCorpus`
    /// does): a close and reopen passes the registry check.
    ///
    /// A completed retrain settles the `.retrainBasis` census count to 0 and
    /// clean, unless a census fold ran during the retrain: the retrain awaits
    /// the corpus, other actor work interleaves there, and a fold may have
    /// taken writes the retrain never trained on, so the duty is marked dirty
    /// and the next census counts it fresh. A degraded retrain leaves the
    /// census owed. A census with no audit cursor yet is left as it is, so
    /// the duty is counted fresh at its first census.
    public func recordRetrainOutcome(_ handle: EstateHandle, completed: Bool) {
        let entryCursor = retrainEntryCensusCursors.removeValue(forKey: handle)
        guard registry[handle] != nil else { return }
        lastReindexCompleted[handle] = completed
        guard completed, var census = dutyCensusByHandle[handle], let cursor = census.cursor else { return }
        if let entryCursor, entryCursor != cursor {
            census.dirty.insert(.retrainBasis)
        } else {
            census.counts[.retrainBasis] = 0
            census.dirty.remove(.retrainBasis)
        }
        dutyCensusByHandle[handle] = census
    }
}
