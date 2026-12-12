import Testing
import Foundation
import LocusKit
import PersistenceKit
import PersistenceKitSQLite
import GeniusLocusKitMigrations
import SQLCipher
@testable import GeniusLocusKit

// Shared setup for the GeometryNormalizationTests suite: the file-header reserve reader, the
// raw reserve=12 fixture builder, the full estate fixture over it and the estate byte snapshot.

// MARK: - File-header reserve reader (pure Foundation, no SQLite connection)

/// Read the reserved-bytes-per-page field from the SQLite 3 file header (offset 20).
/// Returns nil when the file is absent or shorter than the 100-byte header.
func readReserveBytes(at url: URL) throws -> UInt8? {
    let data = try Data(contentsOf: url)
    guard data.count >= 100 else { return nil }
    // SQLite file format 3 specification §1.3.8: byte 20 = "Bytes of reserved space
    // per page." Valid range: 0–255. Apple's SEE sqlite3 sets this to 12 (per-page IV).
    return data[20]
}

// MARK: - Raw-SQLite injected-reserve fixture builder

/// Create a plaintext SQLite file at `url` with per-page reserved bytes set to 12
/// BEFORE any data write. Inserts `rowCount` rows into `fixture_rows` and checkpoints
/// so the reserve geometry propagates from the WAL to the main file.
///
/// The file is opened through `SQLiteOpen.sqliteOpenV2`, the same open path the kit uses,
/// so an open refused by a failed recorded initialisation propagates. The reserve is set
/// with the C API (sqlite3_file_control opcode 38), which has no PRAGMA equivalent and must
/// run BEFORE the first page write; the open path does not expose that ordering. The
/// connection is closed before the engine ever touches the file.
func makeRawReserveEstate(at url: URL, rowCount: Int = 5) throws {
    var db: OpaquePointer?
    let rc = try SQLiteOpen.sqliteOpenV2(
        url.path, &db,
        SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX,
        nil)
    guard rc == SQLITE_OK, let db else {
        throw TestFixtureError.rawSQLiteFailed("open rc=\(rc)")
    }
    defer { sqlite3_close_v2(db) }

    // SQLITE_FCNTL_RESERVE_BYTES (opcode 38 in sqlite3.h): sets the per-page
    // reserved-byte count on the connection. Must be called before the first page write
    // so it is recorded in the file header (byte 20). Subsequent VACUUM would propagate
    // the setting across all pages; for this fixture we rely on header byte 20 alone —
    // matching exactly what Apple's SEE sqlite3 does when it writes reserve=12.
    var reserve: Int32 = 12
    let fcRc = sqlite3_file_control(db, nil, SQLITE_FCNTL_RESERVE_BYTES, &reserve)
    guard fcRc == SQLITE_OK else {
        throw TestFixtureError.rawSQLiteFailed("SQLITE_FCNTL_RESERVE_BYTES rc=\(fcRc)")
    }

    // WAL mode + a table write commits the first page with reserve=12 in the header.
    for sql in ["PRAGMA journal_mode = WAL;",
                "CREATE TABLE fixture_rows (id INTEGER PRIMARY KEY, value TEXT NOT NULL);"] {
        var errPtr: UnsafeMutablePointer<CChar>? = nil
        let execRc = sqlite3_exec(db, sql, nil, nil, &errPtr)
        let msg = errPtr.map { String(cString: $0) }
        if let errPtr { sqlite3_free(errPtr) }
        guard execRc == SQLITE_OK else {
            throw TestFixtureError.rawSQLiteFailed("\(sql) rc=\(execRc) \(msg ?? "")")
        }
    }
    for i in 0..<rowCount {
        var errPtr: UnsafeMutablePointer<CChar>? = nil
        let execRc = sqlite3_exec(
            db, "INSERT INTO fixture_rows (value) VALUES ('row\(i)');", nil, nil, &errPtr)
        if let errPtr { sqlite3_free(errPtr) }
        guard execRc == SQLITE_OK else {
            throw TestFixtureError.rawSQLiteFailed("insert row \(i)")
        }
    }
    // Checkpoint: propagates WAL pages (including header byte 20) to the main file.
    sqlite3_exec(db, "PRAGMA wal_checkpoint(TRUNCATE);", nil, nil, nil)
}

enum TestFixtureError: Error {
    case rawSQLiteFailed(String)
    case reserveUnexpected(got: UInt8, expected: UInt8)
}

// MARK: - Full estate fixture (raw reserve + LocusKit schema + GLK registry)

let geoTestOwner = OwnerCredentials(ownerIdentifier: "geo-normalization-test")
/// The fixed time the fixtures stamp their estates at.
let geoFixtureNow = Date(timeIntervalSince1970: 1_755_000_000)

/// Open a reserve=12 estate through the full stack so the handle is registered in the
/// GLK coordinator and `migrationStorage(for:)` succeeds when `prepare()` is called.
///
/// Order:
///   1. Build the reserve=12 file (closes its connection before step 2).
///   2. Open via SQLiteStorage — plaintext, no encryption.
///   3. Create LocusKit estate schema (CREATE TABLE IF NOT EXISTS — idempotent alongside
///      `fixture_rows`, which the raw step created).
///   4. Stamp the estate `.current`. `prepare` refuses an unstamped estate
///      (`migrationRequired`); on a current stamp it runs the geometry capsule and
///      returns, which is the path these tests exercise.
///   5. Open via kit.open() — registers the storage in `storages[handle]`.
///
/// Tests may call `GLKMigrationCatalog.prepare(kit:handle:now:)` directly after this.
func makeGeometryEstate(
    at url: URL,
    rowCount: Int = 5
) async throws -> (kit: GeniusLocusKit, handle: EstateHandle, storage: SQLiteStorage) {
    try makeRawReserveEstate(at: url, rowCount: rowCount)
    let storage = try SQLiteStorage(configuration: EstateConfiguration(
        estateID: UUID(), backend: .sqlite(url: url, busyTimeout: 5.0)))
    // LocusKit.Estate.create runs DDL migrations (CREATE TABLE IF NOT EXISTS) on the
    // reserve=12 file. No ATTACH is issued — pure DDL — so this succeeds even with
    // nonzero reserve geometry.
    _ = try await LocusKit.Estate.create(storage: storage, owner: geoTestOwner, now: geoFixtureNow)
    try await EstateFormatStore(storage: storage).stamp(.current, now: geoFixtureNow)
    let kit = GeniusLocusKit()
    // InMemoryEstateIdentityKeyStore: keeps the Ed25519 signing key out of the Keychain
    // for temp-dir estates (prevents orphan Keychain entries on test-loop teardown).
    let handle = try await kit.open(
        storage: storage,
        owner: geoTestOwner,
        identityKeyStore: InMemoryEstateIdentityKeyStore(), now: geoFixtureNow)
    return (kit, handle, storage)
}

// MARK: - Estate byte snapshot (the §11 refusal check)

extension GeometryNormalizationTests {
    /// Read the estate file and its `-wal`, keyed by suffix. An absent `-wal`
    /// maps to nil, so a `-wal` that appears or disappears across the call is
    /// a difference too. The `-shm` is left out: it is SQLite's WAL index, not
    /// estate content, and any reader rewrites its read marks, so reading the
    /// stamp alone changes it. SQLite rebuilds it from the `-wal` on open.
    func estateBytes(at url: URL) -> [String: Data?] {
        var bytes: [String: Data?] = [:]
        for suffix in ["", "-wal"] {
            bytes[suffix] = FileManager.default.contents(atPath: url.path + suffix)
        }
        return bytes
    }
}
