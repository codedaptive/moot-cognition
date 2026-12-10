// EstateOpenPosture+resolve.swift
//
// The posture decision without the key origin.
// Part of EstateOpenPosture; the rule it serves is in EstateOpenPosture.swift.

import EstateEncryption
import Foundation
import MootProductIdentity
import OSLog
import PersistenceKit

#if canImport(Security)
import Security
#endif
#if canImport(LocalAuthentication)
import LocalAuthentication
#endif
#if canImport(PersistenceKitSQLite)
import PersistenceKitSQLite
#endif

extension EstateOpenPosture {

    /// Resolve the posture for a catalog record: `resolveWithKeyOrigin(for:)`
    /// without the key origin. Removed in R-81 step 3 once callers switch to
    /// `resolveWithKeyOrigin(for:)`.
    public static func resolve(for record: EstateRecord) throws -> (encryption: EstateEncryptionConfig, posture: Posture) {
        #if canImport(Security) && canImport(PersistenceKitSQLite)
        return try resolve(for: record, custody: KeychainEstateKeyCustody())
        #else
        let resolved = try resolveWithKeyOrigin(for: record)
        return (resolved.encryption, resolved.posture)
        #endif
    }

    #if canImport(Security) && canImport(PersistenceKitSQLite)
    /// Resolve a catalog record through the supplied database-key custody.
    static func resolve(for record: EstateRecord, custody: any EstateKeyCustody = KeychainEstateKeyCustody()) throws
        -> (encryption: EstateEncryptionConfig, posture: Posture)
    {
        let resolved = try resolveWithKeyOrigin(for: record, custody: custody)
        return (resolved.encryption, resolved.posture)
    }
    #endif

    /// Resolve the posture for an estate file that is not a catalog record: the
    /// same decision as `resolveWithKeyOrigin(databaseURL:registered:manifest:)`
    /// without the key origin. Removed in R-81 step 3 once callers switch to
    /// `resolveWithKeyOrigin(databaseURL:registered:manifest:)`.
    public static func resolve(databaseURL: URL, registered: Bool, manifest: EstateManifest.Encryption?) throws
        -> (encryption: EstateEncryptionConfig, posture: Posture)
    {
        #if canImport(Security) && canImport(PersistenceKitSQLite)
        return try resolve(databaseURL: databaseURL, registered: registered, manifest: manifest, custody: KeychainEstateKeyCustody())
        #else
        let resolved = try resolveWithKeyOrigin(databaseURL: databaseURL, registered: registered,
                                                manifest: manifest)
        return (resolved.encryption, resolved.posture)
        #endif
    }

    #if canImport(Security) && canImport(PersistenceKitSQLite)
    /// Resolve a database file through the supplied database-key custody.
    static func resolve(databaseURL: URL, registered: Bool, manifest: EstateManifest.Encryption?,
                        custody: any EstateKeyCustody = KeychainEstateKeyCustody()) throws
        -> (encryption: EstateEncryptionConfig, posture: Posture)
    {
        let resolved = try resolveWithKeyOrigin(databaseURL: databaseURL, registered: registered,
                                                manifest: manifest, custody: custody)
        return (resolved.encryption, resolved.posture)
    }
    #endif
}
