import PersistenceKit

extension GeniusLocusKit {

    /// The database a step-0 check reads, which words its refusals.
    enum ProvisionedDatabase: String {
        case source, backing

        /// The token's name in the refusal for a token minted for another
        /// database.
        var tokenName: String {
            switch self {
            case .source: "the new-database token"
            case .backing: "the backing new-database token"
            }
        }
    }

    /// `provision`'s check of one database against its token, read only, in
    /// order: a stamp read that fails, then any stamp, then an identity that
    /// cannot be computed, then a token minted for another database is
    /// refused with `underlyingEstateFailure`.
    static func admitNewDatabase(
        _ token: NewEstateDatabase, storage: any Storage, as database: ProvisionedDatabase
    ) async throws {
        let role = database.rawValue
        let found: EstateFormatVersion?
        do { found = try await EstateFormatStore(storage: storage).readIfPresent() }
        catch {
            throw GeniusLocusKitError.underlyingEstateFailure(reason: "\(role) database could not be classified: \(error)")
        }
        if let found {
            throw GeniusLocusKitError.underlyingEstateFailure(reason: "\(role) database is not new: stamped \(found)")
        }
        let matches: Bool
        do { matches = try token.isFor(storage) }
        catch {
            throw GeniusLocusKitError.underlyingEstateFailure(
                reason: "\(role) database cannot be matched to the new-database token: \(error)")
        }
        guard matches else {
            throw GeniusLocusKitError.underlyingEstateFailure(
                reason: "\(database.tokenName) was minted for another database")
        }
    }

    /// Whether `provision`'s backing store needs a fresh layout and stamp.
    /// A backing that is the source (none given, or the source's own
    /// instance) is new with the source, and its token is not read. A distinct
    /// backing, for every estate kind, with a token must
    /// pass `admitNewDatabase`; without one it must classify as new (only a
    /// PostgreSQL or InMemory storage can) or stamped current, which is
    /// attached as it is. Every other state is refused.
    static func backingIsNew(
        _ backing: EstateBackingStorage?, source: any Storage
    ) async throws -> Bool {
        guard let backing, !isSameInstance(backing.storage, source) else { return true }
        if let token = backing.newDatabase {
            try await admitNewDatabase(token, storage: backing.storage, as: .backing)
            return true
        }
        let state: EstateDatabaseState
        do { state = try await EstateDatabaseClassifier.classify(storage: backing.storage) }
        catch {
            throw GeniusLocusKitError.underlyingEstateFailure(reason: "backing database could not be classified: \(error)")
        }
        switch state {
        case .new: return true
        case .stamped(.current): return false
        default:
            throw GeniusLocusKitError.underlyingEstateFailure(
                reason: "backing database is neither new nor current: \(state)")
        }
    }

    /// Whether two storages are one instance, so the backing store is the
    /// source and needs no classification of its own. A value-type storage is
    /// never the same instance as another value.
    private static func isSameInstance(_ lhs: any Storage, _ rhs: any Storage) -> Bool {
        guard type(of: lhs) is AnyClass, type(of: rhs) is AnyClass else { return false }
        return (lhs as AnyObject) === (rhs as AnyObject)
    }
}
