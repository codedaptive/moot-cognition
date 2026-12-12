// Flat-layout → catalog-layout adoption: the both-present case. The rationale and the
// retirement steps are in the header of FlatLayoutMigration.swift.

#if GLK_MIGRATION_FLAT_LAYOUT_TO_CATALOG

import Foundation
import LocusKit
import PersistenceKit
import PersistenceKitInMemory
import PersistenceKitSQLite

extension FlatLayoutMigration {

    /// Resolve a default slot claimed by both layouts when that is provable,
    /// then run the move; otherwise behave exactly as `run`.
    ///
    /// `proveSeededOnly` admits the catalog estate without activation and
    /// attaches LocusKit frozen to check the seeded charter criteria. A
    /// refusal leaves the candidate unchanged under S-228 Q1: the main file
    /// and any existing -wal stay byte-identical; an empty -wal or -shm may
    /// appear. A hot-journal rollback after the proof's journal check is
    /// SQLite crash recovery, not a change by the proof.
    ///
    /// Only `.seededOnly` permits removal of the catalog record's owned
    /// files and legacy plaintext marker, disposal of the Keychain key for
    /// the catalog database path, and `run` moving the flat estate in.
    ///
    /// - Parameter ownerIdentifier: the owner credential the product opens
    ///   estates with; the proof passes it to the frozen LocusKit attach.
    /// - Parameter now: the instant the proof's frozen attach opens at; passed
    ///   to `proveSeededOnly`.
    /// - Throws: a file-system error removing a retired file, or whatever
    ///   `run` throws. A failure to read the catalog estate is a refusal,
    ///   not an error: the state is left for the operator.
    public static func reclaimDefaultSlot(configurationDirectory: URL, record: EstateRecord,
                                          ownerIdentifier: String,
                                          now: Date,
                                          fileManager: FileManager = .default,
                                          relocateKey: (URL, URL) throws -> Bool = { try EstateOpenPosture.relocateKey(from: $0, to: $1) }
    ) async throws -> ReclaimOutcome {
        guard pending(configurationDirectory: configurationDirectory, record: record, fileManager: fileManager),
              fileManager.fileExists(atPath: record.databaseURL.path) else {
            return .moved(try run(configurationDirectory: configurationDirectory, into: record,
                                  fileManager: fileManager, relocateKey: relocateKey))
        }
        let flatDatabase = flatURL(EstateCatalogNames.database, in: configurationDirectory)
        if case .refused(let refusal) = await proveSeededOnly(record: record, ownerIdentifier: ownerIdentifier, now: now) {
            GLKLog.kit.error("catalog estate at \(record.databaseURL.path, privacy: .public) not retired: \(refusal.description, privacy: .public)")
            return .refused(flat: flatDatabase, catalog: record.databaseURL, reason: refusal)
        }
        var retired: [String] = []
        for url in record.ownedFileURLs + [record.legacyEncryptionOptOutURL]
        where fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
            retired.append(url.lastPathComponent)
        }
        for failure in EstateOpenPosture.disposeKey(databaseURL: record.databaseURL) {
            GLKLog.kit.error("catalog estate retired but its key could not be removed: \(String(describing: failure), privacy: .public)")
        }
        GLKLog.kit.info("catalog estate at \(record.directory.path, privacy: .public) held only seeded charters; retired \(retired.joined(separator: ", "), privacy: .public)")
        switch try run(configurationDirectory: configurationDirectory, into: record,
                       fileManager: fileManager, relocateKey: relocateKey) {
        case .moved(let files):
            return .reclaimed(retired: retired, moved: files)
        case .nothingToMove, .refused:
            // Unreachable by construction: the flat database was present and
            // the record's database was just removed. Reported as the plain
            // outcome rather than hidden.
            return .moved(.nothingToMove)
        }
    }
}

#endif
