// EstateCatalog+EstateSelector.swift
//
// The split of a `--db <value>` or `register <value>` argument.
// Part of the estate catalog; the overview is in EstateCatalog.swift.

import Foundation
import MootProductIdentity
import OSLog
import Synchronization

extension EstateCatalog {

    /// The split of a `--db <value>` or `register <value>` argument into the
    /// path before the last component and the name that is the last component.
    /// A bare `~` or a leading `~/` expands to the process home and nothing
    /// else does (`~user` stays literal); a relative pathname is relative to
    /// the working directory. A value with no separator has a nil path.
    public struct EstateSelector: Sendable, Equatable {
        public let name: String
        public let path: URL?

        public init(_ value: String) throws {
            let expanded = Self.expandingTilde(value)
            let trimmed = expanded.hasSuffix("/") && expanded.count > 1
                ? String(expanded.dropLast()) : expanded
            guard !trimmed.isEmpty else { throw EstateCatalogError.invalidName(value) }
            if let slash = trimmed.lastIndex(of: "/") {
                let name = String(trimmed[trimmed.index(after: slash)...])
                let dir = String(trimmed[..<slash])
                guard EstateCatalog.isValidName(name) else { throw EstateCatalogError.invalidName(value) }
                let base = dir.isEmpty ? "/" : dir
                self.name = name
                self.path = URL(fileURLWithPath: base, isDirectory: true).standardizedFileURL
            } else {
                guard EstateCatalog.isValidName(trimmed) else { throw EstateCatalogError.invalidName(value) }
                self.name = trimmed
                self.path = nil
            }
        }

        /// `path/name/` when a path was given, nil otherwise.
        public var directory: URL? {
            path?.appendingPathComponent(name, isDirectory: true).standardizedFileURL
        }

        /// `~` and `~/...` become the process home; every other value is
        /// returned unchanged. Deliberately not `expandingTildeInPath`, which
        /// also expands `~user` — only `~` and `~/` expand here.
        static func expandingTilde(_ value: String) -> String {
            let home = NSHomeDirectory()
            if value == "~" { return home }
            if value.hasPrefix("~/") { return home + value.dropFirst(1) }
            return value
        }
    }
}
