// EstateOpenPosture+relocateKey.swift
//
// Moving an estate's key to the account of a new path.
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

    /// Move an estate's key to the account of a new path. The account is a
    /// hash of the estate file's path, so a capsule that moves the file must
    /// move the key first or the moved estate fails closed on its next open.
    ///
    /// Idempotent and crash-safe in either order: a key already at the new
    /// path returns false and touches nothing (a run interrupted after the
    /// copy resumes here); no key at either path returns false (a plaintext
    /// estate, or one never keyed). Otherwise the key found at the old path
    /// (shared group first, then default) is stored under the new account in
    /// the group new keys are minted into, and only then deleted from the old
    /// account. Returns true when a key moved.
    @discardableResult
    public static func relocateKey(from oldDatabaseURL: URL, to newDatabaseURL: URL) throws -> Bool {
        #if canImport(Security) && canImport(PersistenceKitSQLite)
        return try relocateKey(from: oldDatabaseURL, to: newDatabaseURL, custody: KeychainEstateKeyCustody())
        #else
        throw Error.unsupportedPlatform
        #endif
    }

    #if canImport(Security) && canImport(PersistenceKitSQLite)
    /// Relocate a key through one custody for every probe, store and disposal.
    @discardableResult
    static func relocateKey(from oldDatabaseURL: URL, to newDatabaseURL: URL, custody: any EstateKeyCustody = KeychainEstateKeyCustody()) throws -> Bool {
        let newAccount = KeychainKeyStore.estateAccount(for: newDatabaseURL)
        for accessGroup in lookupAccessGroups {
            if try custody.probeExistingKey(account: newAccount, accessGroup: accessGroup) != nil { return false }
        }
        let oldAccount = KeychainKeyStore.estateAccount(for: oldDatabaseURL)
        var found: Data?
        for accessGroup in lookupAccessGroups {
            if let key = try custody.probeExistingKey(account: oldAccount, accessGroup: accessGroup) { found = key; break }
        }
        guard let key = found else { return false }
        do {
            try custody.storeKey(key, account: newAccount, accessGroup: mintAccessGroup)
        } catch {
            throw Error.keychainUnavailable("relocating the estate key: \(error)")
        }
        // The copy is in place; the old item is now surplus. A failure here
        // leaves two items for one key, which the next relocation call sees as
        // "already at the new path" — harmless, and disposal removes both.
        for failure in disposeKey(databaseURL: oldDatabaseURL, custody: custody) {
            logger.error("estate key relocated but the old item could not be removed: \(String(describing: failure), privacy: .public)")
        }
        return true
    }
    #endif

    private static let logger = Logger(subsystem: MootProductIdentity.Logging.subsystem, category: "GeniusLocusKit")
}
