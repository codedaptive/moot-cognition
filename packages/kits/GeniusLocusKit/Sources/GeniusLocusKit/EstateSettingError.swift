// EstateSettingError.swift — GeniusLocusKit
//
// A refused estate setting (the table: EstatePreferenceTable.swift).

import Foundation
import PersistenceKit
import SubstrateTypes

// MARK: - Estate settings

/// A refused estate setting write.
public enum EstateSettingError: Error, Equatable, Sendable, CustomStringConvertible {
    /// The key is not in `EstateSettingKeys`; nothing was written.
    case notASetting(String)

    public var description: String {
        switch self {
        case .notASetting(let key): return "'\(key)' is not an estate setting"
        }
    }
}
