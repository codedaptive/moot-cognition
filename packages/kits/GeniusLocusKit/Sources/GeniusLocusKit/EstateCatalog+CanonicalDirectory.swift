// EstateCatalog+CanonicalDirectory.swift
//
// The canonical comparison form of a directory path.
// Part of the estate catalog; the overview is in EstateCatalog.swift.

import Foundation
import MootProductIdentity
import OSLog
import Synchronization

extension EstateCatalog {

    /// The comparison form of a directory path (`canonicalDirectory(of:)`):
    /// the longest prefix that exists, resolved, and the components after it
    /// that do not exist, as typed.
    struct CanonicalDirectory: Equatable {
        /// The longest existing prefix through `resolvingSymlinksInPath`:
        /// symbolic links resolved and each name in its on-disk case.
        let existing: String
        /// The absent components after `existing`, in order, spelled as typed.
        let tail: [String]
    }

    /// The comparison form of a directory path: standardised lexically (`.`
    /// and `..` resolved without the filesystem, as the transient arm's
    /// directory is), then split at the longest prefix that exists. That
    /// prefix is resolved; the absent tail is kept as typed. The split is
    /// needed because `resolvingSymlinksInPath` leaves a path whose last
    /// component is absent unresolved altogether, so a registered estate on an
    /// unmounted volume or in a deleted folder, named through a link, would
    /// otherwise compare by the link's spelling. A dangling link counts as
    /// absent (`fileExists` follows links), as Rust's `fs::canonicalize` does.
    static func canonicalDirectory(of directory: URL) -> CanonicalDirectory {
        // A relative file URL is taken against the working directory, as Rust's
        // `canonical` takes a relative path.
        let components = directory.absoluteURL.standardizedFileURL.pathComponents
        var count = components.count
        while count > 1,
              !FileManager.default.fileExists(atPath: NSString.path(withComponents: Array(components[..<count]))) {
            count -= 1
        }
        let prefix = URL(fileURLWithPath: NSString.path(withComponents: Array(components[..<count])))
        return CanonicalDirectory(existing: prefix.resolvingSymlinksInPath().standardizedFileURL.path,
                                  tail: Array(components[count...]))
    }

    /// Whether two canonical forms (`canonicalDirectory(of:)`) name the same
    /// directory. Equal forms (Swift `String` equality, so canonically
    /// equivalent spellings such as precomposed and decomposed `é` are equal;
    /// Rust compares bytes; each is its platform filesystem's name identity,
    /// the rule of S-227) are the same
    /// directory. Otherwise they are the same only when the existing prefixes
    /// are equal, the absent tails have the same length and, each component
    /// composed (NFC), differ only in the case of ASCII letters, byte for byte
    /// otherwise, the first tail component is truly
    /// absent rather than a dangling symbolic link, and the existing prefix's
    /// directory looks names up case-insensitively
    /// (`namesAreCaseInsensitive(in:)`). The existing prefix already carries
    /// the on-disk case, so only the absent tail, which the filesystem cannot
    /// spell for us, needs the case rule. The fold is ASCII only because the
    /// probe proves only ASCII folding; a volume's folding of other letters
    /// (`İ`, `ß`, final sigma) need not match any lowercasing, so a non-ASCII
    /// case variant compares exactly. A dangling link leads to another
    /// directory whose case rule the prefix's directory does not tell, so the
    /// tail behind one compares exactly.
    static func sameDirectory(_ a: CanonicalDirectory, _ b: CanonicalDirectory) -> Bool {
        if a == b { return true }
        guard a.existing == b.existing, a.tail.count == b.tail.count, let first = a.tail.first else { return false }
        // Composed first: a file URL's path components can come back
        // decomposed (`É` as `E` plus U+0301), and folding the bare `E` would
        // fold a non-ASCII letter.
        func asciiFolded(_ name: String) -> [UInt8] {
            name.precomposedStringWithCanonicalMapping.utf8.map { (0x41...0x5A).contains($0) ? $0 | 0x20 : $0 }
        }
        guard zip(a.tail, b.tail).allSatisfy({ asciiFolded($0) == asciiFolded($1) }) else { return false }
        for name in [first, b.tail[0]] {
            // `attributesOfItem` does not follow a final link: a result means a
            // dangling link sits where the tail begins.
            if (try? FileManager.default.attributesOfItem(atPath: (a.existing as NSString).appendingPathComponent(name))) != nil {
                return false
            }
        }
        return namesAreCaseInsensitive(in: a.existing)
    }
}
