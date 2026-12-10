import GeniusLocusKit
import Foundation
import LocusKit
import CorpusKitProviders

extension GLKMigrationCatalog {
    /// Bring an opened Locus estate to the current format before the caller
    /// invokes `wireGLKSubstores`. An unstamped estate is refused
    /// (`migrationRequired`) online and offline, and nothing is written: the
    /// catalog never infers that a database is new (S-195, S-213). A new
    /// database takes the current layout through `createCurrentLayout`, with
    /// the token the classifier minted before the store opened. A current estate, and a historical
    /// one at the end of its chain, returns with its source-store declarations
    /// attached on the estate's storage (`openExisting`: no DDL, no write), so
    /// the post-prepare passes read declared tables. Historical estates run the
    /// contiguous compiled chain and return only after the five-signal lane is
    /// verified; physical reclamation remains separately retryable.
    ///
    /// The format stamp is read, and every refusal decided, before any write:
    /// a refused estate is left byte for byte unchanged. Geometry
    /// normalization, which can rewrite the estate file, runs only once the
    /// estate is accepted, and ahead of every capsule and every schema open,
    /// because VACUUM (called by later capsules) fails on estates with nonzero
    /// SQLite reserved-bytes-per-page. Errors are parked by the capsule so a
    /// geometry failure never blocks the estate from opening.
    public static func prepare(
        kit: GeniusLocusKit,
        handle: EstateHandle,
        now: Date = Date(),
        offlineUpgrade: Bool = false
    ) async throws -> GLKMigrationPreparation {
        let storage = try await kit.migrationStorage(for: handle)

        // Read the stamp first. It is a read, so every refusal below leaves the
        // estate untouched.
        let formatStore = EstateFormatStore(storage: storage)
        let found: EstateFormatVersion
        if let stamped = try await formatStore.readIfPresent() {
            if stamped == .current {
                _ = await GeometryNormalizationCapsule.run(storage: storage)
                // The post-prepare passes (quality rank and outcome spelling
                // backfills, canonical payload convergence, template fact
                // re-projection) read the derivation and canonical value
                // tables on this storage next: attach their declarations
                // (no DDL, no write) so those reads are declared here.
                try await GeniusLocusKitSchema.attachRecordedSourceStoreDeclarations(on: storage)
                return GLKMigrationPreparation(
                    format: stamped, migrated: false, migrationState: nil)
            }
            if stamped > .current {
                throw GLKMigrationCatalogError.unsupportedFuture(
                    found: stamped, current: .current)
            }
            if let floor = compiledFloor, stamped < floor {
                throw GLKMigrationCatalogError.belowCompiledFloor(
                    found: stamped, floor: floor)
            }
            // found is between the compiled floor and current — run historical chain.
            found = stamped
        } else {
            // No stamp, and no proof that the database was new: an initialized
            // database whose stamp row is missing (S-195 item 5). Nothing is
            // written; a new database enters through `createCurrentLayout`.
            throw GLKMigrationCatalogError.migrationRequired
        }

        guard offlineUpgrade else { throw GLKMigrationCatalogError.offlineUpgradeRequired }
        // A build whose chain does not reach the current format cannot serve
        // a historical estate; refuse here, ahead of normalization, rather
        // than from inside `runCompiledChain` after the file has been rewritten.
        // The floor traits in Package.swift enable a contiguous run of hops up
        // to 1.19, so with the floor check above this guard leaves no refusal
        // inside the chain for a stamp at or above the floor.
        guard compiledChainReachesCurrent else {
            throw GLKMigrationCatalogError.noHistoricalMigrationsCompiled(current: .current)
        }
        _ = await GeometryNormalizationCapsule.run(storage: storage)
        return try await runCompiledChain(kit: kit, handle: handle, from: found, now: now)
    }

    /// Whether this build compiles the last hop of the chain, 1.18 -> 1.19.
    /// `runCompiledChain` serves a historical estate only when it does.
    private static var compiledChainReachesCurrent: Bool {
        #if GLK_MIGRATION_V1_18_TO_V1_19
        true
        #else
        false
        #endif
    }
}
