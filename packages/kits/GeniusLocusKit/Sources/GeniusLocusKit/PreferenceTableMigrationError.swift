// PreferenceTableMigrationError.swift — GeniusLocusKit
//
// The refusals of the preference table migration step (PreferenceTableMigration.swift).

import FactExtractionKit
import Foundation
import MootProductIdentity

/// A refused preference table migration.
public enum PreferenceTableMigrationError: Error, Equatable, Sendable, CustomStringConvertible {
    /// The file exists and cannot be read.
    case unreadable
    /// The file is not a well formed JSON object.
    case notAnObject
    /// The file repeats a key.
    case repeatsAKey
    /// A moved section is not a JSON object.
    case sectionNotAnObject(String)
    /// A moved value is not a JSON string.
    case notAString(String)
    /// The file writer refused to remove the moved keys; its reason.
    case unwritten(String)

    public var description: String {
        switch self {
        case .unreadable: return "config.json is unreadable"
        case .notAnObject: return "config.json is not a well formed JSON object"
        case .repeatsAKey: return "config.json repeats a key"
        case .sectionNotAnObject(let section): return "config.json \(section) is not a JSON object"
        case .notAString(let key): return "config.json \(key) is not a string"
        case .unwritten(let reason): return reason
        }
    }
}
