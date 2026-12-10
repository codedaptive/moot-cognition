import Foundation
import MootProductIdentity
import CorpusKit
import LocusKit
import OSLog
import SubstrateKernel
import SubstrateTypes
import SynapseKit

private let log = Logger(subsystem: MootProductIdentity.Logging.subsystem, category: "GeniusLocusKit")

extension GeniusLocusKit {
    /// The writer's half of a retire that raced the write (the
    /// FactVectorHalves.swift header, RETIRE RACING A WRITE): called after the rows are written and bit 14
    /// set. When the fact reads retired now, its rows are deleted under
    /// every encoder lane and the bit cleared (`deleteFactVectors`). The bit
    /// was set before this read, so a failed read or delete leaves the
    /// retired fact a holder for the span-encode duty's sweep. Never throws:
    /// the write itself succeeded.
    func reclaimIfRetiredAfterWrite(_ handle: EstateHandle, store: VectorStore, factID: String) async {
        do {
            guard let fact = try await ensureKGStore(for: handle).getKGFact(id: factID),
                  !fact.state.isClusterA
            else { return }
            try await deleteFactVectors(handle, store: store, factID: factID)
        } catch {
            log.warning("factVectors: fact=\(factID, privacy: .public) retired during its write; delete failed (\(error, privacy: .public)) — bit stays set, retried by a later sweep")
        }
    }
}
