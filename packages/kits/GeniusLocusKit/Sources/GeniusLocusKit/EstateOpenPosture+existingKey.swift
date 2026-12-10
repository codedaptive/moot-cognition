// EstateOpenPosture+existingKey.swift
//
// The key of an estate that already exists as ciphertext.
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

    /// The key for an estate that ALREADY EXISTS as ciphertext, without creating
    /// one (K-4). Distinct from `provideKey` on purpose: `provideKey` may create a
    /// first key when nothing is found for a file that is not yet encrypted,
    /// unless it is absent or empty and its own manifest declares encryption.
    /// A new key is wrong for an existing encrypted estate.
    /// A key that cannot be found throws `keychainUnavailable` carrying
    /// `KeychainKeyStore.loadKey`'s fix-it text.
    public static func existingKey(databaseURL: URL) throws -> Data {
        #if canImport(Security) && canImport(PersistenceKitSQLite)
        return try existingKey(databaseURL: databaseURL, custody: KeychainEstateKeyCustody())
        #else
        throw Error.unsupportedPlatform
        #endif
    }

    #if canImport(Security) && canImport(PersistenceKitSQLite)
    /// Load an existing key through the supplied custody without creating one.
    static func existingKey(databaseURL: URL, custody: any EstateKeyCustody = KeychainEstateKeyCustody()) throws -> Data {
        let account = KeychainKeyStore.estateAccount(for: databaseURL)
        for accessGroup in lookupAccessGroups {
            if let existing = try custody.probeExistingKey(account: account, accessGroup: accessGroup) {
                return existing
            }
        }
        // Neither group holds it. `loadKey` makes the final read with no access
        // group named (every group this process may reach) and never creates;
        // its failure is the fix-it the user acts on (missing, malformed, or
        // the Keychain refusing access).
        do {
            let key = try custody.loadKey(account: account, accessGroup: nil)
            guard key.count == keyByteCount else { throw Error.malformedKey(count: key.count) }
            return key
        } catch let error as Error {
            throw error
        } catch {
            throw Error.keychainUnavailable(custodyDetail(error))
        }
    }
    #endif
}
