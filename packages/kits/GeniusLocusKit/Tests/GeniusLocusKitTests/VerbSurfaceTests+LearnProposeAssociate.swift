// VerbSurfaceTests+LearnProposeAssociate.swift
// VerbSurfaceTests: learn, propose and associate round-trips (suite declared in VerbSurfaceTests.swift).

import Testing
import Foundation
import AriaLexiconLib
import LocusKit
import PersistenceKit
import PersistenceKitInMemory
@testable import GeniusLocusKit

extension VerbSurfaceTests {
    // MARK: - learn round-trip

    /// `learn` is live: it derives the reference's genuine lattice anchor from
    /// its `SourceCatalogEntry` (never a sentinel) and persists it, recallable
    /// through `recallLearnedReferences`. P1 mandate satisfied — a real anchor,
    /// not a fabricated identity.
    @Test
    func learnWritesGenuineReference() async throws {
        let (kit, handle) = try await openOneEstate()
        let source = SourceCatalogEntry(
            id: "src-1",
            kind: .user,
            handle: "https://example.com",
            latticeAnchor: .udc("004"),
            firstSeen: Date(timeIntervalSince1970: 1_700_000_000),
            addedBy: "cataloger"
        )
        let reference = try await kit.learn(
            handle, LearnFrame(source: source, handle: "https://example.com/page"))
        #expect(reference.latticeAnchor.udcCode == "004")
        #expect(!reference.latticeAnchor.udcCode.isEmpty)
        #expect(reference.sourceCatalogID == "src-1")

        // Recallable through the live recall surface.
        let refs = try await kit.recallLearnedReferences(handle)
        #expect(refs.count == 1)
        #expect(refs.first?.handle == "https://example.com/page")
    }

    /// `learn` fails loud only on genuinely invalid input — an empty reference
    /// handle maps to a typed `VerbError`.
    @Test
    func learnFailsLoudOnEmptyHandle() async throws {
        let (kit, handle) = try await openOneEstate()
        let source = SourceCatalogEntry(
            id: "src-1",
            kind: .user,
            handle: "https://example.com",
            latticeAnchor: .udc("004"),
            firstSeen: Date(timeIntervalSince1970: 1_700_000_000),
            addedBy: "cataloger"
        )
        await #expect(throws: VerbError.self) {
            _ = try await kit.learn(handle, LearnFrame(source: source, handle: ""))
        }
    }

    // MARK: - propose round-trip

    /// `propose` is now live — delegates to LocusKit. A missing target row
    /// produces `VerbError.underlyingEstateFailure(verb: "propose", ...)`.
    @Test
    func proposeWithMissingTargetThrows() async throws {
        let (kit, handle) = try await openOneEstate()
        let thrown = await #expect(throws: VerbError.self) {
            try await kit.propose(handle, ProposeFrame(target: "nonexistent-row", kind: .amend))
        }
        if case .underlyingEstateFailure(let verb, _)? = thrown {
            #expect(verb == "propose")
        } else {
            Issue.record("expected .underlyingEstateFailure, got \(String(describing: thrown))")
        }
    }

    /// A `propose` against a stale handle raises `estateNotOpen` from
    /// the handle-resolution step, demonstrating the surface still
    /// validates the routing precondition before reporting verb
    /// support.
    @Test
    func proposeOnStaleHandleRaisesEstateNotOpen() async throws {
        let (kit, handle) = try await openOneEstate()
        try await kit.close(handle)
        let thrown = await #expect(throws: GeniusLocusKitError.self) {
            try await kit.propose(handle, ProposeFrame(target: "row-1", kind: .amend))
        }
        if case .estateNotOpen? = thrown {} else {
            Issue.record("expected .estateNotOpen, got \(String(describing: thrown))")
        }
    }

    // MARK: - associate round-trip

    /// `associate` is now live — delegates to LocusKit. Missing endpoint rows
    /// produce `VerbError.underlyingEstateFailure(verb: "associate", ...)`.
    @Test
    func associateWithMissingEndpointsThrows() async throws {
        let (kit, handle) = try await openOneEstate()
        let thrown = await #expect(throws: VerbError.self) {
            try await kit.associate(handle, AssociateFrame(a: "missing-a", b: "missing-b", weight: 0.5))
        }
        if case .underlyingEstateFailure(let verb, _)? = thrown {
            #expect(verb == "associate")
        } else {
            Issue.record("expected .underlyingEstateFailure, got \(String(describing: thrown))")
        }
    }
}
