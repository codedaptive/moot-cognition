// RecipeEstateReadsFake+Facts.swift
//
// The fake's fact verbs: each records its call, then answers from its script
// or throws FakeUnscripted.

import Foundation
@testable import GeniusLocusKit
import LocusKit
import SubstrateML
import SubstrateTypes
@testable import CognitionKit

extension RecipeEstateReadsFake {
    func factsNearest(_ handle: EstateHandle, probe: FactProbe, limit: Int) async throws -> [FactVectorMatch] {
        calls.append("factsNearest: \(handle.estateUUID) \(probe) \(limit)")
        guard let nearest else { throw FakeUnscripted(verb: "factsNearest") }
        return try await nearest(handle, probe, limit)
    }

    func factsMatchingText(_ handle: EstateHandle, text: String, limit: Int) async throws -> [FactLexicalMatch] {
        calls.append("factsMatchingText: \(handle.estateUUID) \(text) \(limit)")
        guard let matching else { throw FakeUnscripted(verb: "factsMatchingText") }
        return try await matching(handle, text, limit)
    }

    func memoriesForFacts(_ handle: EstateHandle, factIDs: [String], limit: Int) async throws -> [String: [FactMemoryMatch]] {
        calls.append("memoriesForFacts: \(handle.estateUUID) \(factIDs) \(limit)")
        guard let memories else { throw FakeUnscripted(verb: "memoriesForFacts") }
        return try await memories(handle, factIDs, limit)
    }
}
