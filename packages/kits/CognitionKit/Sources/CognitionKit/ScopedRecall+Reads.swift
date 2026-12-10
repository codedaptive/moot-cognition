// Over 150 lines: the file holds one function, `run(reads:...)`, whose body
// alone is longer than that. The body is one sequential flow and is kept whole
// rather than split into helpers.

import Foundation
import GeniusLocusKit
import LocusKit

extension ScopedRecall {
    /// Runs scoped recall through the supplied reads; the public entry passes
    /// the GeniusLocusKit actor.
    static func run(
        reads: some RecipeEstateReads,
        handle: EstateHandle,
        cue: String,
        query: String,
        filter: LocusKit.Filter,
        wing: String,
        limit: Int,
        scopeHits: Int = defaultScopeHits,
        seedFacts: Int = defaultSeedFacts,
        factMatches: Int = defaultFactMatches
    ) async throws -> [ScopedMatch] {
        let safeLimit = max(1, limit)
        let safeScopeHits = max(1, scopeHits)
        let safeSeedFacts = max(1, seedFacts)
        let safeFactMatches = max(1, factMatches)
        let base: LocusKit.Filter = wing.isEmpty ? filter : .all([filter, .inWing(wing)])

        // 1a. CUE HITS: the corpus lanes only (BM25 and vector), raw order,
        //     body-free. The scope needs ids, not bodies. Not unionBest. Its
        //     locus lane admits every drawer the frame allows, newest first,
        //     which would make the scope the estate's recent history rather
        //     than the cue's matches. A drawer enters the scope by matching the
        //     cue's text or by being tunnelled to one that does.
        let cueFrame = LocusKit.RecallFrame(
            filterChain: [base], hydrationLevel: .bitmapOnly, limit: safeScopeHits,
            ordering: .byEventTimeDesc)
        let cueRequest = GLKRecallRequest(
            frame: cueFrame,
            mode: .corpusOnly,
            scoring: .raw,
            limit: safeScopeHits,
            fallback: .allowDegraded,
            queryText: cue,
            origin: .internal,
            // The door this recipe serves. The trace rows and the developer
            // signal log file name carry it.
            door: "recall_scoped",
            // Sub-span scoring is an additive-cost stage this caller does not
            // request. Every caller names the switch.
            subSpanScoring: .off)
        let cueResult = try await reads.recall(handle, cueRequest)
        var hitIDs: [String] = []
        var seen: Set<String> = []
        for hit in cueResult.hits where seen.insert(hit.id.lowercased()).inserted {
            hitIDs.append(hit.id)
        }

        // 1a'. SEED FACTS — the facts the cue reaches: the nearest by fact
        //      vector (the cue encoded as a query against each fact's
        //      subject and body halves), then the BM25 matches over each
        //      fact's search projection, each read in its own order,
        //      deduplicated by fact id (first occurrence wins). With no
        //      active span encoder the vector read is empty and the BM25
        //      read seeds alone. The source memory of each seed fact joins
        //      the scope: facts are the estate's distilled knowledge about a
        //      subject, and the cards they came from belong to the cue's
        //      neighbourhood whether or not the cue's own words appear in
        //      them. A source outside the caller's wing or filter is dropped
        //      by the search stage's frame, not here.
        let nearest = try await reads.factsNearest(handle, probe: .text(cue), limit: safeSeedFacts)
        let lexical = try await reads.factsMatchingText(handle, text: cue, limit: safeSeedFacts)
        var seedFactIDs: [String] = []
        var seedSources: [String] = []
        var seenFacts: Set<String> = []
        for (factID, sourceDrawerID) in nearest.map({ ($0.factID, $0.sourceDrawerID) })
            + lexical.map({ ($0.factID, $0.sourceDrawerID) })
        where seenFacts.insert(factID).inserted {
            seedFactIDs.append(factID)
            seedSources.append(sourceDrawerID)
        }
        var factIDs: [String] = []
        for source in seedSources where !source.isEmpty && seen.insert(source.lowercased()).inserted {
            factIDs.append(source)
        }

        // 1a''. FACT MATCH: for each seed fact, in the same order, the memories
        //       that state it. `memoriesForFacts` scores every seed fact's two
        //       halves against every span-indexed drawer's span rows in one pass
        //       over the drawers, so the scan is paid once per recall. This reaches
        //       cards that say what the fact says without being its source and
        //       without sharing the cue's words. No score floor. The question
        //       search decides what ranks.
        let stated = try await reads.memoriesForFacts(handle, factIDs: seedFactIDs, limit: safeFactMatches)
        var factMatchIDs: [String] = []
        for factID in seedFactIDs {
            for match in stated[factID] ?? []
            where seen.insert(match.drawerID.lowercased()).inserted {
                factMatchIDs.append(match.drawerID)
            }
        }
        if hitIDs.isEmpty && factIDs.isEmpty && factMatchIDs.isEmpty { return [] }

        // 1b. TUNNEL FAR-ENDS — every drawer an active tunnel links to a hit
        //     or a fact source, either direction, drawer endpoints only
        //     (room-level edges name no drawer). Fact-matched memories are
        //     not walked: they joined by resemblance, not by the cue, and
        //     their tunnels would widen the scope a second step away.
        //     One batched read of every kind, both directions, for all the
        //     anchors; the far-ends are then taken per anchor in anchor
        //     order, each anchor's outgoing tunnels before its incoming ones,
        //     each group in `filedAt` then id order. Bounded only by the
        //     `tunnelCap` denial-of-service guard.
        let anchors = hitIDs + factIDs
        let touching = try await reads.activeTunnels(
            in: handle, kinds: Set(TunnelKind.allCases), touching: anchors, direction: .both)
        var outgoingBySource: [String: [Tunnel]] = [:]
        var incomingByTarget: [String: [Tunnel]] = [:]
        for tunnel in touching {
            if let source = tunnel.sourceDrawerId { outgoingBySource[source, default: []].append(tunnel) }
            if let target = tunnel.targetDrawerId { incomingByTarget[target, default: []].append(tunnel) }
        }
        var tunnelIDs: [String] = []
        outer: for id in anchors {
            for tunnel in (outgoingBySource[id] ?? []) + (incomingByTarget[id] ?? []) {
                for far in [tunnel.sourceDrawerId, tunnel.targetDrawerId] {
                    guard let far, seen.insert(far.lowercased()).inserted else { continue }
                    tunnelIDs.append(far)
                    if tunnelIDs.count >= tunnelCap { break outer }
                }
            }
        }
        let hitSet = Set(hitIDs.map { $0.lowercased() })
        let factSet = Set(factIDs.map { $0.lowercased() })
        let factMatchSet = Set(factMatchIDs.map { $0.lowercased() })
        let scope = Set(hitIDs + factIDs + factMatchIDs + tunnelIDs)

        // 2. QUESTION SEARCH inside the scope: the ordinary ranked recall,
        //    the frame carrying the id set beside the caller's filter (and
        //    wing). Full hydration so each match carries its body.
        let searchFrame = LocusKit.RecallFrame(
            filterChain: [base, .idIn(scope)], hydrationLevel: .full, limit: safeLimit,
            ordering: .byEventTimeDesc)
        let searchRequest = GLKRecallRequest(
            frame: searchFrame,
            mode: .unionBest,
            scoring: .matrixAware,
            limit: safeLimit,
            fallback: .allowDegraded,
            queryText: query,
            origin: .internal,
            door: "recall_scoped",
            subSpanScoring: .off)
        let result = try await reads.recall(handle, searchRequest)
        // The room is the parent node's display name, "" when unknown.
        let nodeNames = try await RoomNameResolution.resolve(
            kit: reads, handle: handle, parentNodeIds: result.hits.map { $0.drawer?.parentNodeId })
        return result.hits.compactMap { hit -> ScopedMatch? in
            guard let drawer = hit.drawer else { return nil }
            return ScopedMatch(
                id: drawer.id,
                room: RoomNameResolution.room(drawer.parentNodeId, in: nodeNames),
                content: drawer.content,
                score: Double(hit.score.final),
                source: hitSet.contains(drawer.id.lowercased()) ? "hit"
                    : factSet.contains(drawer.id.lowercased()) ? "fact"
                    : factMatchSet.contains(drawer.id.lowercased()) ? "fact-match" : "tunnel",
                spanHit: RoomNameResolution.spanHit(of: hit))
        }
    }
}
