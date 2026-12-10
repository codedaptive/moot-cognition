// EstateCatalog+verifyFilesStayInside.swift
//
// The check that an estate's files are regular files inside its directory.
// Part of the estate catalog; the overview is in EstateCatalog.swift.

import Foundation
import MootProductIdentity
import OSLog
import Synchronization

extension EstateCatalog {

    /// The estate directory itself must not be a symbolic link, and every estate
    /// file that exists must be a regular file inside the estate directory. A
    /// link at the directory would hand its target's files over as the estate's;
    /// a symbolic link among the files would let a manifest that looks right
    /// front for a database somewhere else. Both are refused. A directory that
    /// does not exist yet is not refused.
    public static func verifyFilesStayInside(_ record: EstateRecord) throws {
        // attributesOfItem(atPath:) describes the link itself, not its target,
        // so a link at the estate directory shows as a symbolic link here. The
        // resolve below follows links, so without this check a hand-made link
        // at the estate directory would pass as the estate it points at.
        // `URL.path` already drops any trailing separator, so the stat is on the
        // bare path; a stat of `link/` would follow the link.
        if let attributes = try? FileManager.default.attributesOfItem(atPath: record.directory.path),
           attributes[.type] as? FileAttributeType == .typeSymbolicLink {
            throw EstateCatalogError.unreadableEstateManifest(
                url: record.manifestURL,
                detail: "'\(record.directory.path)' is a symbolic link, not an estate directory")
        }
        let directory = record.directory.resolvingSymlinksInPath().standardizedFileURL.path
        for url in record.ownedFileURLs {
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { continue }
            if attributes[.type] as? FileAttributeType == .typeSymbolicLink {
                throw EstateCatalogError.unreadableEstateManifest(
                    url: record.manifestURL,
                    detail: "\(url.lastPathComponent) is a symbolic link; estate files must be regular files in \(record.directory.path)")
            }
            let resolved = url.resolvingSymlinksInPath().standardizedFileURL.path
            guard resolved.hasPrefix(directory + "/") else {
                throw EstateCatalogError.unreadableEstateManifest(
                    url: record.manifestURL,
                    detail: "\(url.lastPathComponent) resolves outside the estate directory")
            }
        }
    }
}
