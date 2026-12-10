// ManifestPreferenceFold.swift — GeniusLocusKit
//
// The `mootx01 upgrade` step that carries an estate's settings out of its
// manifest (`estate_meta`) into its preferences table: the
// keys `EstateSettingKeys` declares, which may still sit as manifest rows
// under the same key strings.
//
// 1. Read the manifest rows whose key is a setting (LocusKit `ManifestRows`).
//    None: the step ends and writes nothing, not even the table.
// 2. Copy each value byte for byte into the table, in one transaction, except
//    a key the table already holds a row for (readable or not): that value
//    was written by this build after it was installed, so it is the newer
//    choice and is kept.
// 3. Only after that transaction commits, remove every setting row from the
//    manifest, in one transaction. A failure here leaves the rows in place
//    and the next run carries them again (step 2 skips what it copied).
//
// A second run reads no setting rows and does nothing. The readers read the
// table only; nothing reads these manifest rows after this step.
//
// SQLite estates: `mootx01 upgrade` runs it inside its preference step.
// PostgreSQL is forward-only (Bob's ruling): the upgrade does not fold a
// PostgreSQL estate.

import Foundation
import LocusKit
import PersistenceKit

/// The manifest preference fold.
public enum ManifestPreferenceFold {
    /// What one run did. Both lists are sorted by key.
    public struct Report: Equatable, Sendable {
        /// The setting keys the manifest held (and this run removed from it).
        public let found: [String]
        /// The keys this run wrote into the table: `found` less the keys the
        /// table already held.
        public let copied: [String]

        public init(found: [String], copied: [String]) {
            self.found = found
            self.copied = copied
        }
    }

    /// Fold the manifest settings of the estate in `storage` into `table`
    /// (the same estate's preferences table). `now` stamps the copied rows.
    ///
    /// - Throws: the storage error. When the table write fails the manifest
    ///   is unchanged; when the removal fails the table already holds every
    ///   value and the manifest still holds the rows.
    public static func run(storage: any Storage, table: EstatePreferenceTable, now: Date) async throws -> Report {
        let held = try await ManifestRows.values(in: storage, matching: EstateSettingKeys.contains)
        guard !held.isEmpty else { return Report(found: [], copied: []) }
        let found = held.keys.sorted()
        var toCopy: [(String, String)] = []
        for key in found {
            if try await !table.holdsRow(key) { toCopy.append((key, held[key]!)) }
        }
        if !toCopy.isEmpty { try await table.setSettings(toCopy, now: now) }
        try await ManifestRows.remove(found, from: storage)
        return Report(found: found, copied: toCopy.map(\.0))
    }
}
