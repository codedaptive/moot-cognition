// EstateFormatError.swift
//
// The errors `EstateFormatStore` throws when an estate's stable format stamp
// is absent, is not the one this runtime serves, or cannot be read.

/// Current-runtime format errors. Concrete migration availability is owned by
/// the optional migration catalog, not by this core module.
public enum EstateFormatError: Error, Sendable, Equatable, CustomStringConvertible {
    /// The estate predates the stable format stamp or was created by an SDK
    /// that did not opt into the migration catalog.
    case migrationRequired(current: EstateFormatVersion)
    /// The estate carries a stable format other than the one this runtime can
    /// serve. An upgrade-capable host must run its compiled migration chain.
    case unsupported(found: EstateFormatVersion, current: EstateFormatVersion)
    /// A format-ledger lookup failed, a registered table or singleton could not
    /// be read, or a returned singleton could not be decoded, regardless of
    /// registration. This is corruption/backend failure, never "unstamped".
    case storage(reason: String)

    public var description: String {
        switch self {
        case .migrationRequired:
            return "estate is initialized but carries no format stamp; run mootx01 upgrade with the estate stopped"
        case let .unsupported(found, current):
            return "estate format \(found) is not directly supported by GLK \(current)"
        case let .storage(reason):
            return "estate format storage failure: \(reason)"
        }
    }
}
