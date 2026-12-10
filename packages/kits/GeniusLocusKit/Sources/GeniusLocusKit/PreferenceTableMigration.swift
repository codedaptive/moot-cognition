// PreferenceTableMigration.swift — GeniusLocusKit
//
// The `mootx01 upgrade` step that moves an estate's preferences out of the
// settings `config.json` into its preferences table (R1):
// `recall.effort`, `recall.candidate_pick`, `fact_extraction.judge` and
// `fact_extraction.threshold_mode` (`EstatePreferenceRow.movedFromSettings`).
//
// 1. The file is read with the readers' rules: well formed
//    (`FactJSONKeys.wellFormed`), parsed, no repeated key, an object, each
//    moved section an object, each moved value a string. Anything else
//    refuses the step and changes nothing (neither the table nor the file).
// 2. Once per estate: each moved value is copied exactly into a row the table
//    does not already hold, with the import marker
//    (`EstatePreferenceTable.importSettings`), in one transaction. A row the
//    table holds is kept (a value set before the upgrade). An estate that
//    holds the marker (imported before, or provisioned after the move) takes
//    nothing, so a row cleared after the import stays cleared, and a new
//    estate never takes stale values the shared file still keeps for an
//    estate not yet upgraded.
// 3. Only after that transaction commits, and only when the caller says no
//    other estate still reads this file's values (`mayRemoveFromSettings`),
//    are the moved keys removed from the file, through
//    `MootProductIdentity.Settings.removeValues`.
//
// The host imports every other registered estate that shares the file in the
// same run (`importInto`) before it lets the keys go. A second run copies
// nothing and finds nothing left to remove: a no-op.
// Nothing reads the moved keys from the file after this step; a file that
// still holds them (another registered estate not yet upgraded) holds them
// only for that estate's upgrade to copy.

import FactExtractionKit
import Foundation
import MootProductIdentity

/// The preference table migration step.
public enum PreferenceTableMigration {
    /// What one run did.
    public struct Report: Equatable, Sendable {
        /// The moved rows the file held, in `movedFromSettings` order.
        public let found: [EstatePreferenceRow]
        /// The rows this run wrote into the table.
        public let copied: [EstatePreferenceRow]
        /// Whether the moved keys were removed from the file.
        public let removedFromSettings: Bool
    }

    /// The moved values `settingsDirectory/config.json` holds, by row; empty
    /// when the file, a section or a key is absent.
    ///
    /// - Throws: `PreferenceTableMigrationError` for a file the readers refuse.
    public static func movedValues(settingsDirectory: URL) throws -> [EstatePreferenceRow: String] {
        let url = settingsDirectory.appendingPathComponent("config.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        guard let data = try? Data(contentsOf: url) else { throw PreferenceTableMigrationError.unreadable }
        // Well formed and parsed before the repeat check, the readers' order.
        guard FactJSONKeys.wellFormed(data),
              let parsed = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) else {
            throw PreferenceTableMigrationError.notAnObject
        }
        guard !FactJSONKeys.hasDuplicate(data) else { throw PreferenceTableMigrationError.repeatsAKey }
        guard let root = parsed as? [String: Any] else { throw PreferenceTableMigrationError.notAnObject }
        var values: [EstatePreferenceRow: String] = [:]
        for moved in EstatePreferenceRow.movedFromSettings {
            guard let rawSection = root[moved.section] else { continue }
            guard let section = rawSection as? [String: Any] else {
                throw PreferenceTableMigrationError.sectionNotAnObject(moved.section)
            }
            guard let raw = section[moved.key] else { continue }
            guard let text = raw as? String else { throw PreferenceTableMigrationError.notAString(moved.row.rawValue) }
            values[moved.row] = text
        }
        return values
    }

    /// Copy `values` into `table` once: the rows it does not hold, with the
    /// import marker, in one transaction; nothing when the table holds the
    /// marker. Returns the rows copied, in `movedFromSettings` order.
    ///
    /// - Throws: the table's storage error.
    public static func importInto(_ table: EstatePreferenceTable, values: [EstatePreferenceRow: String],
                                  now: Date) async throws -> [EstatePreferenceRow] {
        guard try await !table.settingsImported() else { return [] }
        let held = try await table.values()
        let toCopy = EstatePreferenceRow.movedFromSettings.map(\.row).filter { values[$0] != nil && held[$0] == nil }
        try await table.importSettings(toCopy.map { ($0, values[$0]!) }, now: now)
        return toCopy
    }

    /// Run the step for one estate: copy the moved values into `table`, then
    /// remove them from the file when `mayRemoveFromSettings` agrees. `now`
    /// stamps the copied rows.
    ///
    /// - Throws: `PreferenceTableMigrationError`, or the table's storage
    ///   error (the file is then unchanged).
    public static func run(
        settingsDirectory: URL,
        table: EstatePreferenceTable,
        now: Date,
        mayRemoveFromSettings: @Sendable () async -> Bool
    ) async throws -> Report {
        let values = try movedValues(settingsDirectory: settingsDirectory)
        let toCopy = try await importInto(table, values: values, now: now)
        let found = EstatePreferenceRow.movedFromSettings.map(\.row).filter { values[$0] != nil }
        guard !found.isEmpty else { return Report(found: [], copied: toCopy, removedFromSettings: false) }
        guard await mayRemoveFromSettings() else { return Report(found: found, copied: toCopy, removedFromSettings: false) }
        var bySection: [(section: String, keys: [String])] = []
        for moved in EstatePreferenceRow.movedFromSettings where values[moved.row] != nil {
            if let index = bySection.firstIndex(where: { $0.section == moved.section }) {
                bySection[index].keys.append(moved.key)
            } else {
                bySection.append((moved.section, [moved.key]))
            }
        }
        do {
            for entry in bySection {
                try MootProductIdentity.Settings.removeValues(entry.keys, fromSection: entry.section,
                                                              configurationDirectory: settingsDirectory)
            }
        } catch let error as MootProductIdentity.Settings.WriteError {
            throw PreferenceTableMigrationError.unwritten(error.reason)
        }
        return Report(found: found, copied: toCopy, removedFromSettings: true)
    }
}
