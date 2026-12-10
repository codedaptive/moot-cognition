// EstatePreferenceTable+settingsImport.swift — GeniusLocusKit
//
// The settings-import marker and the upgrade's one copy (the table: EstatePreferenceTable.swift).

import Foundation
import PersistenceKit
import SubstrateTypes

extension EstatePreferenceTable {

    /// The marker row recording that this estate took the settings file's
    /// moved values once (`PreferenceTableMigration`), or is a new estate that
    /// never needed them (provision writes it). It names no
    /// `EstatePreferenceRow`, so `values()` skips it.
    static let settingsImportedKey = "preferences.settings_imported"

    /// Whether the estate already took the settings file's values (or never
    /// needs them).
    public func settingsImported() async throws -> Bool {
        guard try await exists() else { return false }
        let rows = try await storage.rowStore.query(table: Self.tableName,
            where: .eq(Column(table: Self.tableName, name: "key"), .text(Self.settingsImportedKey)))
        return !rows.isEmpty
    }

    /// Write `rows` and the import marker in one transaction, creating the
    /// table when absent: the upgrade's one copy, never repeated.
    ///
    /// - Throws: `JevJudgeSettingError.jevRowNeedsJevSetter` for a Jev row
    ///   (nothing written).
    public func importSettings(_ rows: [(EstatePreferenceRow, String)], now: Date) async throws {
        guard rows.allSatisfy({ !EstatePreferenceRow.jevRows.contains($0.0) }) else {
            throw JevJudgeSettingError.jevRowNeedsJevSetter
        }
        try await write(rows.map { ($0.0.rawValue, $0.1) } + [(Self.settingsImportedKey, "1")], now: now)
    }

    /// Record that the estate needs no settings import (a new estate).
    public func markSettingsImported(now: Date) async throws {
        try await write([(Self.settingsImportedKey, "1")], now: now)
    }
}
