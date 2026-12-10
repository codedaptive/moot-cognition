// EstateOpenPosture+encryptionPending.swift
//
// Whether a plaintext estate holds a key: encryption pending.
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

    /// The notice an open reports for an estate whose file is still plaintext
    /// while a key exists for it (R-32): `mootx01 upgrade` encrypts it with
    /// that key. GeniusLocusKit owns the wording; callers print it as given.
    public static let encryptionPendingNotice = "encryption pending: run mootx01 upgrade"

    /// `encryptionPending(databaseURL:registered:)` for a catalog record. A
    /// record whose backend keeps no database file (PostgreSQL) has no file
    /// to be pending, so it answers false.
    public static func encryptionPending(for record: EstateRecord) throws -> Bool {
        #if canImport(Security) && canImport(PersistenceKitSQLite)
        return try encryptionPending(for: record, custody: KeychainEstateKeyCustody())
        #else
        guard case .sqlite = record.backend else { return false }
        return try encryptionPending(databaseURL: record.databaseURL, registered: record.kind == .registered)
        #endif
    }

    #if canImport(Security) && canImport(PersistenceKitSQLite)
    /// Check a catalog record for pending encryption through the supplied custody.
    static func encryptionPending(for record: EstateRecord, custody: any EstateKeyCustody = KeychainEstateKeyCustody()) throws -> Bool {
        guard case .sqlite = record.backend else { return false }
        return try encryptionPending(databaseURL: record.databaseURL, registered: record.kind == .registered, custody: custody)
    }
    #endif

    /// True when a registered estate's file is plaintext and a key exists for
    /// it: the estate is meant to be encrypted, its open stays plaintext
    /// (`resolve` decides from the header), and the caller reports
    /// `encryptionPendingNotice`. A transient estate has no custody, so it is
    /// never pending. Read-only: it never creates a key and never reads key
    /// bytes. It asks only whether a key item exists for the path
    /// (`keyItemExists`), so `mootx01 db list` raises no Keychain prompt per
    /// legacy estate. Throws when the Keychain itself fails, so a locked
    /// Keychain is never reported as "nothing pending". The Rust twin is
    /// `EstateOpenPosture::encryption_pending`.
    public static func encryptionPending(databaseURL: URL, registered: Bool) throws -> Bool {
        #if canImport(Security) && canImport(PersistenceKitSQLite)
        return try encryptionPending(databaseURL: databaseURL, registered: registered, custody: KeychainEstateKeyCustody())
        #else
        guard fileState(at: databaseURL) == .plaintext else { return false }
        #if MOOTX01_HARNESS_KEYFILE
        // HARNESS BUILDS: the key file beside the database is the custody,
        // as in `resolve`.
        if harnessKeyPathOccupied(databaseURL) { return registered }
        #endif
        guard registered else { return false }
        return false
        #endif
    }

    #if canImport(Security) && canImport(PersistenceKitSQLite)
    /// Check key-item presence through the supplied custody without reading key bytes.
    static func encryptionPending(databaseURL: URL, registered: Bool, custody: any EstateKeyCustody = KeychainEstateKeyCustody()) throws -> Bool {
        guard fileState(at: databaseURL) == .plaintext else { return false }
        #if MOOTX01_HARNESS_KEYFILE
        // HARNESS BUILDS: the key file beside the database is the custody,
        // as in `resolve`.
        if harnessKeyPathOccupied(databaseURL) { return registered }
        #endif
        guard registered else { return false }
        let account = KeychainKeyStore.estateAccount(for: databaseURL)
        // `lookupAccessGroups` ends with nil (no group named), which searches
        // every group this process may reach: the same search `existingKey`'s
        // final read makes, so the two never disagree about a key existing.
        for accessGroup in lookupAccessGroups {
            if try custody.keyItemExists(account: account, accessGroup: accessGroup) { return true }
        }
        return false
    }
    #endif
}
