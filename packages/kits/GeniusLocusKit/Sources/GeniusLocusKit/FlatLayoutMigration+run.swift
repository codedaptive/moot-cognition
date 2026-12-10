// Flat-layout → catalog-layout adoption: the pending checks and the move. The rationale and the
// retirement steps are in the header of FlatLayoutMigration.swift.

#if GLK_MIGRATION_FLAT_LAYOUT_TO_CATALOG

import Foundation
import LocusKit
import MootProductIdentity
import OSLog
import PersistenceKit
import PersistenceKitInMemory
import PersistenceKitSQLite

extension FlatLayoutMigration {

    /// The flat files this code moves, in move order. Siblings first, the
    /// main database last (see the header of FlatLayoutMigration.swift for why).
    static let moveOrder: [String] = [
        EstateCatalogNames.queue, EstateCatalogNames.queueWAL, EstateCatalogNames.queueSHM,
        EstateCatalogNames.vectors,
        EstateCatalogNames.drainLease,
        EstateCatalogNames.manifest, EstateCatalogNames.pid,
        EstateCatalogNames.legacyEncryptionOptOut,
        EstateCatalogNames.databaseWAL, EstateCatalogNames.databaseSHM,
        EstateCatalogNames.database,
    ]

    /// True when a flat database sits at `configurationDirectory`: an
    /// adoption, or a refusal, is ahead of the next catalog open. The
    /// commands that own the daemon ask this BEFORE they open the catalog,
    /// so the resident is stopped only when a move is actually due and
    /// before the open performs it.
    public static func pending(configurationDirectory: URL, fileManager: FileManager = .default) -> Bool {
        fileManager.fileExists(atPath: flatURL(EstateCatalogNames.database, in: configurationDirectory).path)
    }

    /// True when a flat database sits at `configurationDirectory` and `record`
    /// is the registered default estate, the only record a flat estate can
    /// become.
    public static func pending(configurationDirectory: URL, record: EstateRecord,
                               fileManager: FileManager = .default) -> Bool {
        guard record.kind == .registered, record.name == EstateCatalog.defaultName else { return false }
        return pending(configurationDirectory: configurationDirectory, fileManager: fileManager)
    }

    /// Run the move. Idempotent: a migrated machine returns `.nothingToMove`;
    /// a run interrupted mid-move resumes on the next call.
    ///
    /// - Parameter relocateKey: moves the estate's key from the flat database
    ///   path to the record's database path; `EstateOpenPosture.relocateKey`
    ///   in production, a recorder in tests.
    /// - Throws: the key relocation error, or the file-system error of the
    ///   rename that failed. Files moved before the failure stay moved; the
    ///   flat database is still in place, so the next run resumes.
    public static func run(configurationDirectory: URL, into record: EstateRecord,
                           fileManager: FileManager = .default,
                           relocateKey: (URL, URL) throws -> Bool = { try EstateOpenPosture.relocateKey(from: $0, to: $1) }
    ) throws -> Outcome {
        guard pending(configurationDirectory: configurationDirectory, record: record, fileManager: fileManager) else {
            return .nothingToMove
        }
        let flatDatabase = flatURL(EstateCatalogNames.database, in: configurationDirectory)
        if fileManager.fileExists(atPath: record.databaseURL.path) {
            logger.error("flat estate at \(flatDatabase.path, privacy: .public) and catalog estate at \(record.databaseURL.path, privacy: .public) both exist; refusing")
            return .refused(flat: flatDatabase, catalog: record.databaseURL)
        }
        try fileManager.createDirectory(at: record.directory, withIntermediateDirectories: true)
        if try relocateKey(flatDatabase, record.databaseURL) {
            logger.info("estate key moved to the account of \(record.databaseURL.path, privacy: .public)")
        }
        var moved: [String] = []
        for name in moveOrder {
            let source = flatURL(name, in: configurationDirectory)
            guard fileManager.fileExists(atPath: source.path) else { continue }
            do {
                try fileManager.moveItem(at: source, to: record.directory.appendingPathComponent(name, isDirectory: false))
            } catch CocoaError.fileNoSuchFile {
                // Another opener carried this file across between the
                // existence check and the rename (see the header of FlatLayoutMigration.swift).
                continue
            }
            moved.append(name)
        }
        logger.info("flat estate moved into \(record.directory.path, privacy: .public): \(moved.joined(separator: ", "), privacy: .public)")
        return .moved(files: moved)
    }

    static func flatURL(_ name: String, in configurationDirectory: URL) -> URL {
        configurationDirectory.appendingPathComponent(name, isDirectory: false)
    }
}

#endif
