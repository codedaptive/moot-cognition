import GeniusLocusKit
import Foundation

/// Errors owned by the optional migration catalog. The current GLK runtime
/// never contains this historical compatibility policy.
public enum GLKMigrationCatalogError: Error, Sendable, Equatable,
    CustomStringConvertible
{
    case noHistoricalMigrationsCompiled(current: EstateFormatVersion)
    case belowCompiledFloor(found: EstateFormatVersion, floor: EstateFormatVersion)
    case unsupportedFuture(found: EstateFormatVersion, current: EstateFormatVersion)
    case offlineUpgradeRequired
    /// The estate has no format stamp and the caller passed no proof that its
    /// database was new (S-195, S-213): an initialized database whose stamp
    /// row is missing. Refused with nothing written; `mootx01 upgrade`
    /// recovers it. A new database goes through `createCurrentLayout`.
    case migrationRequired
    /// `createCurrentLayout` found a stamp on the estate's database. The stamp
    /// is read before the token's identity is checked, so a stamped database
    /// answers this case whatever database the token names. Refused with
    /// nothing written.
    case notNewDatabase(found: EstateFormatVersion)
    /// `createCurrentLayout` was given a token whose database identity
    /// (`NewEstateDatabase.isFor`) is not the estate storage's: the token
    /// proves another database new, not this one. Refused with nothing written.
    case tokenForAnotherDatabase

    public var description: String {
        switch self {
        case .offlineUpgradeRequired:
            return "matrix storage upgrade required; run mootx01 upgrade with the estate stopped"
        case .migrationRequired:
            return "estate is initialized but carries no format stamp; run mootx01 upgrade with the estate stopped"
        case let .notNewDatabase(found):
            return "estate format \(found) is already stamped; only a new database takes the current layout"
        case .tokenForAnotherDatabase:
            return "the new-database token was minted for another database"
        case let .noHistoricalMigrationsCompiled(current):
            return "this GLK \(current) build contains no historical migration capsules"
        case let .belowCompiledFloor(found, floor):
            return "estate format \(found) is below this build's compiled migration floor \(floor)"
        case let .unsupportedFuture(found, current):
            return "estate format \(found) is newer than this GLK \(current) runtime"
        }
    }
}
