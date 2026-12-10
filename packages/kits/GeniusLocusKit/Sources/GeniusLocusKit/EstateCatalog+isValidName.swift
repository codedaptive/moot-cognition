// EstateCatalog+isValidName.swift
//
// The estate-name rule.
// Part of the estate catalog; the overview is in EstateCatalog.swift.

import Foundation
import MootProductIdentity
import OSLog
import Synchronization

extension EstateCatalog {

    /// An estate name is one path component: non-empty, not `.` or `..`,
    /// and free of path separators.
    public static func isValidName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".."
            && !name.contains("/") && !name.contains("\\")
    }
}
