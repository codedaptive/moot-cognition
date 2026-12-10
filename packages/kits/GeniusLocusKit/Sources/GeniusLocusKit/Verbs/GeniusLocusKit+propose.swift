import Foundation
import MootProductIdentity
import IntellectusLib
import OSLog
import CryptoKit
import CorpusKit
import EngramLib
import FactExtractionKit
import LocusKit
import PersistenceKit
import SynapseKit
import SubstrateTypes

public extension GeniusLocusKit {
    // MARK: - propose

    /// Create a proposal targeting a row in the estate addressed by `handle`.
    ///
    /// Maps the Brain layer's `GeniusLocusKit.ProposalKind` routing label to
    /// the substrate's `LocusKit.ProposalKind` bitmap axis via
    /// `mapBrainKindToSubstrate`, constructs a `LocusKit.ProposeFrame`, and
    /// delegates to `Estate.propose`. LocusKit failures become `VerbError`
    /// via `remap`, including typed discipline refusals. Per cookbook §10.7.
    @discardableResult
    func propose(_ handle: EstateHandle, _ frame: ProposeFrame) async throws -> LocusKit.Proposal {
        try requireMounted(handle, verb: "propose")
        let estate = try estate(for: handle)
        let locusKind = Self.mapBrainKindToSubstrate(frame.kind)
        let locusFrame = LocusKit.ProposeFrame(
            target: frame.target,
            kind: locusKind,
            justification: frame.justification
        )
        do {
            return try await estate.propose(locusFrame, now: Date())
        } catch {
            throw remap(verb: "propose", estateID: handle.estateUUID.uuidString, error: error)
        }
    }
}
