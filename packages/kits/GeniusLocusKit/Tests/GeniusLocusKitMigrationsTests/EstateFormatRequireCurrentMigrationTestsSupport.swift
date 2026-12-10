import Foundation
import Testing
@testable import GeniusLocusKit
import GeniusLocusKitMigrations
import LocusKit
import PersistenceKit
import PersistenceKitSQLite
import SQLCipher


// Shared setup for the EstateFormatRequireCurrentTests suite: the estate-file snapshot and the raw
// reserve=12 fixture. The reserve=12 file is built through the raw SQLite C API, as
// GeometryNormalizationTests does; this suite carries its own copy of that fixture. The raw API
// is test-only, as in that target.

// MARK: - Estate-file snapshot

/// The estate file and its `-wal`, by presence and bytes. A missing file is
/// `nil`, so a `-wal` that appears or disappears across the call is a difference.
/// The `-shm` is left out: it is SQLite's WAL index, rewritten by any reader.
struct EstateFiles: Equatable {
    let main: Data?
    let wal: Data?

    init(at url: URL) {
        main = FileManager.default.contents(atPath: url.path)
        wal = FileManager.default.contents(atPath: url.path + "-wal")
    }
}

// MARK: - Raw reserve=12 fixture

enum RawFixtureError: Error {
    case sqlite(String)
}

/// Builds a plaintext SQLite file whose per-page reserve is 12 bytes, the
/// geometry Apple's SEE-provisioned SQLite writes. The reserve is set with
/// `sqlite3_file_control` before the first page write, because it has no PRAGMA.
/// The rows are checkpointed so the header with reserve=12 reaches the main file.
func makeReserve12File(at url: URL) throws {
    var db: OpaquePointer?
    let rc = try SQLiteOpen.sqliteOpenV2(
        url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil)
    guard rc == SQLITE_OK, let db else {
        throw RawFixtureError.sqlite("open rc=\(rc)")
    }
    defer { sqlite3_close_v2(db) }

    var reserve: Int32 = 12
    let fcRc = sqlite3_file_control(db, nil, SQLITE_FCNTL_RESERVE_BYTES, &reserve)
    guard fcRc == SQLITE_OK else {
        throw RawFixtureError.sqlite("SQLITE_FCNTL_RESERVE_BYTES rc=\(fcRc)")
    }

    let statements = [
        "PRAGMA journal_mode = WAL;",
        "CREATE TABLE fixture_rows (id INTEGER PRIMARY KEY, value TEXT NOT NULL);",
        "INSERT INTO fixture_rows (value) VALUES ('row-0');",
        "INSERT INTO fixture_rows (value) VALUES ('row-1');",
    ]
    for sql in statements {
        let execRc = sqlite3_exec(db, sql, nil, nil, nil)
        guard execRc == SQLITE_OK else {
            throw RawFixtureError.sqlite("\(sql) rc=\(execRc)")
        }
    }
    sqlite3_exec(db, "PRAGMA wal_checkpoint(TRUNCATE);", nil, nil, nil)
}

/// The reserved-bytes-per-page field from the SQLite file header (byte 20).
func reserveByte(at url: URL) throws -> UInt8 {
    let data = try Data(contentsOf: url)
    guard data.count > 20 else {
        throw RawFixtureError.sqlite("file is shorter than the header")
    }
    return data[20]
}
