// EstateDatabaseClassifier.swift
//
// S-195's states of an estate database, read before any store opens on it.
//
// A creation stamp is only for a NEW database (S-195 item 1, S-213). "New"
// means EMPTY (S-234 R-1): on SQLite, an absent path or a zero-length file (R-38),
// read from the path by `sqliteFile(at:)` before any storage is built; on
// PostgreSQL and InMemory, a storage that holds no table (PersistenceKit
// `Storage.hasNoTables()`, SPEC B-34). A SQLite storage is never new once it
// is built: PersistenceKit's open sets WAL and writes page 1 (S-518), so a
// just-built storage is a non-empty file with no tables, the shape S-234 R-1
// refuses, and `classify(storage:)` reads its ledger instead. A database
// with no PersistenceKit schema ledger and no claim to newness is not an
// estate and is refused. The ledger is created by the first store open
// (LocusKit's `DrawerStore.init`, reached from `Estate.create` and
// `kit.open`), so the facts must be read before that open; the stamp read
// after it cannot tell a new database from an initialized one whose stamp row
// is missing (K-742).
//
// The proof of newness, its identity and the states sit in NewEstateDatabase.swift,
// EstateDatabaseIdentity.swift and EstateDatabaseState.swift.

import Foundation
import PersistenceKit

/// Classifies a database before any store opens on it (S-195, S-234 R-1).
public enum EstateDatabaseClassifier {
    /// The kit id whose ledger row the classifier reads. Any kit id answers
    /// the one question asked here (does the ledger exist); the format kit's
    /// own id is used so a present ledger also reports the stamp table's
    /// registration.
    private static let formatKitID = "GLKEstateFormat"

    /// Classify `storage`, on which no store has opened. Writes nothing to
    /// the database.
    ///
    /// PostgreSQL and InMemory: the reads run in this order, and the first
    /// answer returns:
    /// - no table at all (`hasNoTables()`): `.new`, before any other read, so
    ///   not even the stamp table's declaration is registered;
    /// - tables but no PersistenceKit ledger: `.notAnEstate`;
    /// - a ledger without a stamp row: `.migrationRequired`; with one:
    ///   `.stamped`.
    ///
    /// SQLite: never `.new`. Building the storage already wrote page 1, so
    /// there is no table read; the ledger is read as `classifyExistingSQLite`
    /// reads it, and no ledger is `.notAnEstate`. A new SQLite database takes
    /// its token from `sqliteFile(at:)`, before the storage is built.
    ///
    /// A `.new` token carries `storage`'s identity (`EstateDatabaseIdentity`).
    /// Every PersistenceKit failure, the table read's included, and an
    /// identity that cannot be computed throw `EstateFormatError.storage`,
    /// never `.new`.
    public static func classify(storage: any Storage) async throws -> EstateDatabaseState {
        if case .sqlite = storage.configuration.backend { return try await ledgerState(storage) }
        if try await storageRead({ try await storage.hasNoTables() }) {
            return .new(NewEstateDatabase(identity: try EstateDatabaseIdentity(of: storage)))
        }
        return try await ledgerState(storage)
    }

    /// SQLite, before any `Storage` is built at `url`.
    ///
    /// - A token: nothing is at the path, or a zero-length regular file with
    ///   no non-empty `-wal` or `-journal` sibling (R-38): a new database. The
    ///   token carries the identity of `url`'s path (`EstateDatabaseIdentity`).
    /// - nil: a non-empty regular file. Open a storage on it and call
    ///   `classifyExistingSQLite(storage:)`.
    /// - Throws `EstateFormatError.storage`, with nothing written and no token:
    ///   - the path cannot be inspected (any `lstat` failure but ENOENT);
    ///   - the path is new and its parent directory cannot be resolved, so the
    ///     token would have no identity;
    ///   - a directory: S-195's "new" is an absent path or a zero-length
    ///     regular file only;
    ///   - a symbolic link, whatever it points at (a directory, a regular
    ///     file, or nothing). PersistenceKit refuses to open a database through
    ///     a link (a pre-planted link is a security risk), and a dangling one
    ///     would have SQLite create a file at its target, so no link is new or
    ///     opened;
    ///   - anything else that is not a regular file (a FIFO, socket or device).
    public static func sqliteFile(at url: URL) throws -> NewEstateDatabase? {
        guard try sqlitePathIsNew(url) else { return nil }
        return NewEstateDatabase(identity: try .sqlite(at: url))
    }

    /// `sqliteFile(at:)`'s read of the path: true for a new database, false
    /// for a non-empty regular file; every refusal throws.
    private static func sqlitePathIsNew(_ url: URL) throws -> Bool {
        let path = url.path
        var atPath = stat()
        guard lstat(path, &atPath) == 0 else {
            // errno is read straight after the failing call: any later call may
            // overwrite it.
            let code = errno
            if code == ENOENT { return true }
            throw EstateFormatError.storage(
                reason: "cannot inspect the database path \(path): \(String(cString: strerror(code)))")
        }
        let kind = atPath.st_mode & S_IFMT
        if kind == S_IFLNK {
            throw EstateFormatError.storage(
                reason: "the database path \(path) is a symbolic link, not a database file")
        }
        if kind == S_IFDIR {
            throw EstateFormatError.storage(
                reason: "the database path \(path) is a directory, not a database file")
        }
        guard kind == S_IFREG else {
            throw EstateFormatError.storage(reason: "the database path \(path) is not a regular file")
        }
        switch EstateOpenPosture.fileState(at: url) {
        case .absent, .empty: return true
        case .plaintext, .ciphertext: return false
        }
    }

    /// SQLite, on a storage over an existing non-empty file (`sqliteFile(at:)`
    /// returned nil), before any store opens on it. Never `.new`: on SQLite only
    /// `sqliteFile(at:)` mints the token, so there is no table read here. An
    /// absent ledger is `.notAnEstate` (S-234 R-1), whether or not the file holds
    /// tables; a present ledger is `.migrationRequired` without a stamp row and
    /// `.stamped` with one. Every PersistenceKit failure throws
    /// `EstateFormatError.storage`.
    public static func classifyExistingSQLite(storage: any Storage) async throws -> EstateDatabaseState {
        try await ledgerState(storage)
    }

    /// The states after the table read: `.notAnEstate` without a ledger,
    /// otherwise the stamp read's state.
    private static func ledgerState(_ storage: any Storage) async throws -> EstateDatabaseState {
        switch try await storageRead({ try await storage.schemaLedgerVersion(for: formatKitID) }) {
        case .absent: return .notAnEstate
        case .version: return try await stampedState(storage)
        }
    }

    private static func storageRead<T>(_ read: () async throws -> T) async throws -> T {
        do { return try await read() }
        catch { throw EstateFormatError.storage(reason: String(describing: error)) }
    }

    private static func stampedState(_ storage: any Storage) async throws -> EstateDatabaseState {
        guard let found = try await EstateFormatStore(storage: storage).readIfPresent() else {
            return .migrationRequired
        }
        return .stamped(found)
    }
}
