// EstateCatalog+removeManifest.swift
//
// Deleting the `estate.json` of an estate whose database is absent.
// Part of the estate catalog; the overview is in EstateCatalog.swift.

import Foundation
import MootProductIdentity
import OSLog
import Synchronization

extension EstateCatalog {

    /// Delete `estate.json` of the inspected registered SQLite estate whose
    /// database file is absent. Writes nothing and touches no other file. These
    /// validation refusals precede removal and do not modify the directory:
    /// - `unknownName` when no registered record carries `expected.name`; a
    ///   transient record of the same name does not count, even if expected.
    /// - `recordMismatch` when `expected` is transient or its normalised
    ///   directory path or full backend differs from the registered record.
    ///   This check precedes all filesystem inspection and absence success.
    /// - `notSQLiteEstate` when the matching estate is not on SQLite.
    /// - `databaseFilePresent` when anything is at the database path.
    /// - `unreadableEstateManifest` when `verifyFilesStayInside` refuses the
    ///   estate (a symbolic-linked directory or owned file), when the manifest
    ///   path holds something other than a regular file, or when the lstat of
    ///   the database or manifest path fails for a reason other than "no such
    ///   file".
    ///
    /// Directory paths are normalised by `lexicalDirectoryPath`, without
    /// filesystem lookup (a `..` directly under `/` names `/`), then compared by
    /// UTF-8 bytes, as are PostgreSQL connection strings. A `recordMismatch`
    /// carries the two records' directory URLs as stored; the normalised paths
    /// are only compared. Selector
    /// aliases, symbolic links, case folding and Unicode canonical equivalence
    /// must not widen the match beyond the record the caller inspected. This
    /// checks the receiver's snapshot; it does not reload the catalog or
    /// atomically bind catalog lookup to unlink.
    /// For a matching record, no manifest or no estate directory is success and
    /// creates nothing. A failed removal is `unwritableCatalog` naming the manifest.
    public func removeManifest(of expected: EstateRecord) throws {
        let name = expected.name
        // Kind-filtered like `requireRegistered`: after `open(selecting:)` a
        // transient record of the same name sits first, and `record(named:)`
        // would return it.
        guard let record = records.first(where: { $0.kind == .registered && $0.name == name }) else {
            throw EstateCatalogError.unknownName(name)
        }
        // Synthesised decoding bypasses EstateRecord.init, so both directories
        // are normalised here, by `lexicalDirectoryPath`: no filesystem lookup
        // and no change to Unicode spelling, which file-path standardisation
        // can make.
        let expectedKey = Self.lexicalDirectoryPath(expected.directory.path)
        let actualKey = Self.lexicalDirectoryPath(record.directory.path)
        // Swift String equality accepts canonical equivalents. This boundary
        // requires the inspected bytes, for the directory keys and a PostgreSQL
        // connection string alike.
        let backendMatches = switch (expected.backend, record.backend) {
        case (.sqlite, .sqlite):
            true
        case let (.postgresql(expectedConnection), .postgresql(actualConnection)):
            expectedConnection.utf8.elementsEqual(actualConnection.utf8)
        case (.sqlite, .postgresql), (.postgresql, .sqlite):
            false
        }
        guard expected.kind == .registered,
              expectedKey.utf8.elementsEqual(actualKey.utf8),
              backendMatches else {
            throw EstateCatalogError.recordMismatch(
                name: name,
                expectedDirectory: expected.directory,
                actualDirectory: record.directory)
        }
        // A PostgreSQL estate keeps its data behind a connection string, so no
        // file in its directory shows whether it holds any.
        guard record.backend == .sqlite else { throw EstateCatalogError.notSQLiteEstate(name) }
        // lstat describes the path itself without following a link, so a
        // dangling link counts as present; fileExists(atPath:) follows links and
        // would read it as absent. Only the database file is checked; its
        // sidecars and the queue, vectors and lease files are not.
        let url = record.manifestURL
        switch Self.lstatState(of: record.databaseURL) {
        case .present:
            throw EstateCatalogError.databaseFilePresent(url: record.databaseURL)
        case .unknown(let reason):
            throw EstateCatalogError.unreadableEstateManifest(
                url: url, detail: "cannot tell whether \(record.databaseURL.path) exists: \(reason); nothing removed")
        case .absent:
            break
        }
        try Self.verifyFilesStayInside(record)
        switch Self.lstatState(of: url) {
        case .absent:
            return
        case .unknown(let reason):
            throw EstateCatalogError.unreadableEstateManifest(
                url: url, detail: "cannot tell whether \(url.path) exists: \(reason); nothing removed")
        case .present(let isRegularFile):
            guard isRegularFile else {
                throw EstateCatalogError.unreadableEstateManifest(url: url, detail: "not a regular file; left in place")
            }
        }
        // The file is removed without being read: its content is not consulted.
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            throw EstateCatalogError.unwritableCatalog(url: url, detail: String(describing: error))
        }
    }

    /// What an lstat of one path shows, for `removeManifest`.
    private enum LstatState: Equatable {
        /// lstat failed with "no such file" (ENOENT): nothing is at the path.
        case absent
        /// Something is at the path; `isRegularFile` is false for a directory,
        /// a symbolic link (dangling or not) or any other type.
        case present(isRegularFile: Bool)
        /// lstat failed for another reason (for example "not a directory" or
        /// "permission denied"), which proves neither presence nor absence.
        case unknown(String)
    }

    /// lstat of `url`, without following a link at its last component. Only
    /// ENOENT counts as absent, matching the Rust port's `NotFound`.
    private static func lstatState(of url: URL) -> LstatState {
        var info = stat()
        if lstat(url.path, &info) == 0 {
            return .present(isRegularFile: info.st_mode & S_IFMT == S_IFREG)
        }
        let code = errno
        if code == ENOENT { return .absent }
        return .unknown(String(cString: strerror(code)))
    }
}
