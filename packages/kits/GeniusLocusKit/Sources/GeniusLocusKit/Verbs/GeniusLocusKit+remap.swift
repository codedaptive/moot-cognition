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
    // MARK: - Error remapping

    /// Translate an error caught from a LocusKit verb dispatch into a
    /// `VerbError`. A `LocusKitError.notSupported` (or an
    /// `.invalidContent` whose message contains "not yet implemented")
    /// is normalised to `VerbError.notSupportedByEstate(verb:)` so callers
    /// see one case for any genuinely-unsupported dispatch. All nine ARIA
    /// verbs are live; this path remains the generic fallback for any verb
    /// whose dependency is unavailable. A `LocusKitError.disciplineViolation`
    /// whose reason is exactly `DrawerStore.everAcceptedExpungeRefusal` (LocusKit S-3,
    /// a drawer that was ever accepted) becomes the typed
    /// `VerbError.everAcceptedRefused(verb:)`. That LocusKit S-3 check runs first;
    /// every other discipline violation becomes `VerbError.disciplineViolation`
    /// with `from` and `to` carried unchanged as raw belief states and `reason`
    /// carried as display text. Remaining LocusKit errors become
    /// `VerbError.underlyingEstateFailure(verb:reason:)`.
    ///
    /// `GeniusLocusKitError` cases (notably `.estateNotOpen` raised by
    /// `estate(for:)`) are passed through unchanged so callers can
    /// distinguish a stale handle from a verb-level fault.
    ///
    /// When `estateID` is non-empty and monitoring is enabled, emits a
    /// `geniuslocus.estate.verb_error` metric tagged with the verb name
    /// and estate id. Off-path cost is one Atomic<Bool>
    /// load (~1 ns) — no impact when monitoring is disabled.
    internal func remap(verb: String, estateID: String = "", error: Error) -> Error {
        // Telemetry: emit verb error at the GLK boundary.
        // Only emitted when estateID is known; GeniusLocusKitError pass-through
        // cases (estateNotOpen) originate before verb dispatch so estateID may
        // be unavailable — those do not emit (they are routing errors, not
        // verb errors, and the caller handles them directly).
        if !estateID.isEmpty {
            Intellectus.report(.metric(
                name: GLKMetricName.verbError,
                value: 1.0,
                tags: ["estate_id": estateID, "verb": verb],
                ts: Date().timeIntervalSince1970
            ))
        }
        if let glkError = error as? GeniusLocusKitError {
            return glkError
        }
        // LocusKitError.notSupported is the canonical fail-loud path for
        // verbs whose dependencies are not yet implemented. Maps to
        // notSupportedByEstate so ARIA callers receive a typed, structured
        // error rather than an opaque underlyingEstateFailure.
        if let locusError = error as? LocusKitError,
           case .notSupported = locusError {
            return VerbError.notSupportedByEstate(verb: verb)
        }
        if let locusError = error as? LocusKitError,
           case .invalidContent(let detail) = locusError,
           detail.contains("not yet implemented") {
            return VerbError.notSupportedByEstate(verb: verb)
        }
        // S-3 (LOCUSKIT_SPEC § S-3): the reason is LocusKit's exported
        // constant, compared whole, so the refusal crosses the GLK boundary
        // as a type and no caller reads its text.
        if let locusError = error as? LocusKitError,
           case .disciplineViolation(_, _, let reason) = locusError,
           reason == DrawerStore.everAcceptedExpungeRefusal {
            return VerbError.everAcceptedRefused(verb: verb)
        }
        if let locusError = error as? LocusKitError,
           case .disciplineViolation(let from, let to, let reason) = locusError {
            return VerbError.disciplineViolation(verb: verb, from: from, to: to, reason: reason)
        }
        return VerbError.underlyingEstateFailure(verb: verb, reason: "\(error)")
    }
}
