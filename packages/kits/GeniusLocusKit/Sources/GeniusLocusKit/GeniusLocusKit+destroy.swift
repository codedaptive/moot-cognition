// GeniusLocusKit+destroy.swift
//
// `destroy`: tear down derived recall state and vectors, then close.
// Part of the estate lifecycle; the design contract is in EstateLifecycle.swift.

import Foundation
import MootProductIdentity
import IntellectusLib
import OSLog
import CorpusKit
import CorpusKitProviders
import LocusKit
import PersistenceKit
import SubstrateML
import SynapseKit

public extension GeniusLocusKit {

    /// Tear down an estate's derived recall state and vectors, then close it.
    ///
    /// This disposes of no key and rewrites no canonical row (R-217). The
    /// elevated `mootx01 db delete` owns permanent retirement: it removes the
    /// estate's files and keys under R-13, R-33 and R-217.
    ///
    /// Teardown sequence:
    ///   1. Calls `Corpus.destroyRecallIndex()` on the registered corpus (if any).
    ///      Must happen BEFORE `close(_:)` because `close` calls `storage.close()`
    ///      to release the SQLite connection, and the corpus teardown needs the
    ///      connection open to execute its SQL DELETE operations.
    ///   2. Calls `VectorStore.destroyAllVectors()` on the registered vector store
    ///      (if any), for the same reason — before the storage connection is closed.
    ///      WHOLE-ESTATE PRECONDITION (R-239): this is the ONLY
    ///      shared-lifecycle path allowed to use the broad whole-table vector
    ///      teardown, and only because the estate itself is being destroyed —
    ///      every row in this estate's vectors table belongs to the estate, the
    ///      estate is closed and deregistered immediately after (step 3). The
    ///      elevated `mootx01 db delete` separately removes files and keys.
    ///      Recall-index lifecycle paths
    ///      (engine destroyRecallIndex, legacy Corpus destroyRecallIndex,
    ///      migration teardown) are all ownership-scoped and never call it.
    ///   3. Calls `close(_:)`, which drops every per-estate registry entry and
    ///      closes the storage GLK retained for the handle, releasing the SQLite
    ///      connection. It flushes nothing: `LocusKit.Estate.close()` is a no-op.
    ///      If the handle is already closed (`.estateNotOpen`), this step is
    ///      skipped.
    ///
    /// Attached CorpusKit has no content or passage table. This call destroys
    /// only its derived recall state; canonical Drawer content remains under
    /// LocusKit ownership until the estate backing store itself is erased.
    ///
    /// - Parameters:
    ///   - storage: Not read. Teardown acts on the corpus and vector store
    ///     registered for `handle`, and `close(_:)` closes the storage GLK
    ///     retained for `handle`, whatever instance is passed here.
    ///   - corpusStorage: Not read, for the same reason as `storage`.
    ///   - handle: The estate handle to destroy.
    /// - Throws: Any error from `close(_:)` or sub-store teardown.
    func destroy(
        storage: any Storage,
        corpusStorage: (any Storage)? = nil,
        handle: EstateHandle
    ) async throws {
        // Capture the registered corpus and vector store BEFORE close() drops them
        // from the registries.
        let corpus = corpusKits[handle]
        let vectorStore = vectorStores[handle]

        // Step 1: Destroy the Corpus recall index (BM25 + internal vectors) BEFORE
        // calling close(). close() calls storage.close(), which releases the
        // SQLite connection. Sub-store teardown must happen while the connection is
        // still open so the corpus and vector store SQL writes (DELETE rows, clear
        // BM25 index) can complete. Order matters:
        //   sub-store teardown → close() → storage connection released
        //
        // The corpus and vector store are removed from the registry by close() (step 3),
        // but we captured them above so we still hold live references for teardown.
        if let corpus = corpus {
            do {
                try await corpus.destroyRecallIndex()
                Self.lifecycleLog.info(
                    "destroy: Corpus recall index cleared for \(handle.estateUUID, privacy: .public)"
                )
            } catch {
                // Rethrown: destroy stops here, so VectorStore teardown and close()
                // do not run for this call.
                Self.lifecycleLog.error(
                    "destroy: Corpus recall index teardown failed for \(handle.estateUUID, privacy: .public): \(error, privacy: .public)"
                )
                throw GeniusLocusKitError.underlyingEstateFailure(
                    reason: "Corpus destroy failed: \(error)"
                )
            }
        }

        // Step 2: Destroy the vectors in the registered VectorStore. For a GLK
        // estate this is the Corpus's shared store (see wireSubstores).
        if let vectorStore = vectorStore {
            do {
                try await vectorStore.destroyAllVectors()
                Self.lifecycleLog.info(
                    "destroy: VectorStore cleared for \(handle.estateUUID, privacy: .public)"
                )
            } catch {
                Self.lifecycleLog.error(
                    "destroy: VectorStore teardown failed for \(handle.estateUUID, privacy: .public): \(error, privacy: .public)"
                )
                throw GeniusLocusKitError.underlyingEstateFailure(
                    reason: "VectorStore destroy failed: \(error)"
                )
            }
        }

        // Step 3: Close the estate through the standard coordinator path.
        // This drops every per-estate registry entry (registry, corpusKits,
        // vectorStores, mountStates, storages, etc.) and closes the storage GLK
        // retained for the handle, releasing the SQLite connection. It flushes
        // nothing: LocusKit.Estate.close() is a no-op.
        // Sub-store teardown (steps 1–2) must complete before this call.
        if registry[handle] != nil {
            try await close(handle)
        }

        Self.lifecycleLog.info("destroyed estate \(handle.estateUUID, privacy: .public)")
    }
}
