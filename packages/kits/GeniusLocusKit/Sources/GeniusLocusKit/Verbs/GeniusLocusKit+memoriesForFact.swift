// GeniusLocusKit+memoriesForFact.swift
//
// Part of the kg-fact vector reads. Their scoring, visibility and model
// rules are in FactVectorScoring.swift's header.

import Foundation
import CorpusKit
import CorpusKitProviders
import LocusKit
import SubstrateTypes
import SynapseKit

public extension GeniusLocusKit {
    /// The memories that state a fact: the fact's two stored halves against
    /// the span rows of every visible drawer whose bit 27 is set; one match
    /// per drawer, its best pair (the fact half and span index that produced
    /// it). Best first, ties by drawer id. `[]` when the fact is not visible
    /// or has no rows under the active model, and for `limit <= 0`.
    ///
    /// The single-fact form of `memoriesForFacts`, which it calls with one
    /// id; the scan and the scores are that read's.
    ///
    /// - Throws: `GeniusLocusKitError.estateNotOpen` if `handle` is stale;
    ///   `GeniusLocusKitError.underlyingEstateFailure` when the drawer read
    ///   degraded (a partial drawer set is never scored).
    func memoriesForFact(_ handle: EstateHandle, factID: String, limit: Int) async throws -> [FactMemoryMatch] {
        try await memoriesForFacts(handle, factIDs: [factID], limit: limit)[factID] ?? []
    }
}
