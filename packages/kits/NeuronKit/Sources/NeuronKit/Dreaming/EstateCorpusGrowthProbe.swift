// EstateCorpusGrowthProbe.swift
//
// The production `CorpusGrowthProbe` (CorpusGrowthProbe.swift) over GeniusLocusKit.

import Foundation
import GeniusLocusKit
import OSLog

// MARK: - Production adapter

/// Production `CorpusGrowthProbe` over `GeniusLocusKit`'s surface: scoped
/// LSA maintenance (`maintainScopedLSA`), the corpus vocabulary anchor and
/// the retrain-basis duty. Lives in NeuronKit — it imports both
/// NeuronKit (`CorpusGrowthProbe`) and GeniusLocusKit, which are the
/// only two packages that see both the protocol and the GLK surface.
public struct EstateCorpusGrowthProbe: CorpusGrowthProbe {

    private let handle: EstateHandle
    private let kit: GeniusLocusKit

    private static let log = Logger(
        subsystem: NeuronKitLogging.subsystem,
        category: "NeuronKit"
    )

    /// Construct a probe over the addressed estate.
    ///
    /// - Parameters:
    ///   - handle: The estate whose Corpus growth this probe tracks.
    ///   - kit: The GeniusLocusKit actor that owns the estate registry.
    public init(handle: EstateHandle, kit: GeniusLocusKit) {
        self.handle = handle
        self.kit = kit
    }

    public func maintainScopedBasis(now: Date) async throws -> Bool {
        // Wing LSA is off: nothing to maintain (GeniusLocusKit.wingLSAEnabled).
        guard GeniusLocusKit.wingLSAEnabled else { return true }
        return try await kit.maintainScopedLSA(handle, now: now)
    }

    /// Current vocabulary anchor via `GeniusLocusKit.corpusVocabAnchor(handle:)`.
    public func vocabAnchor() async throws -> Int {
        try await kit.corpusVocabAnchor(handle: handle)
    }

    /// Full corpus basis retrain through GLK's retrain-basis duty: one
    /// `enqueueDuty` and one `drainDuty`. The drain runs `reindexCorpus`
    /// under the duty stream's claim lease, as a claimed QueueKit job, and a
    /// completed drain settles the retrain census.
    ///
    /// The drain's report carries the outcome: a completed retrain pays 1
    /// unit and a degraded one 0. When another live process holds the claim
    /// lease nothing runs here and this returns `false` at once, without
    /// waiting out the lease, so the caller keeps its baseline.
    ///
    /// - Throws: when the retrain-basis enqueue or claim fails (GeniusLocusKit
    ///   `counterExhausted` for a refused stamp, `estateNotOpen` for a stale
    ///   handle, or a failed claim; nothing runs), or when the retrain itself
    ///   throws (its claimed job is completed with concerns); the daemon
    ///   reports `auto_reindex_error` and keeps its baseline.
    @discardableResult
    public func reindex(now: Date) async throws -> Bool {
        try await runRetrainBasisDuty(
            kit: kit, handle: handle, now: now, log: Self.log,
            prefix: "auto-reindex", retrained: "corpus retrained"
        )
    }
}
