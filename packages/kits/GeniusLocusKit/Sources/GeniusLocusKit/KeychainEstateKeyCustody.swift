import Foundation

#if canImport(Security) && canImport(PersistenceKitSQLite)
import MootProductIdentity
import PersistenceKitSQLite

/// Production database-key custody, preserving the posture probes and the
/// Keychain store's operations and errors behind the S-324 test seam.
struct KeychainEstateKeyCustody: EstateKeyCustody {
    /// Read through the posture's Security-framework probe.
    func probeExistingKey(account: String, accessGroup: String?) throws -> Data? {
        try EstateOpenPosture.probeExistingKey(account: account, accessGroup: accessGroup)
    }

    /// Check presence through the posture's attributes-only probe.
    func keyItemExists(account: String, accessGroup: String?) throws -> Bool {
        try EstateOpenPosture.keyItemExists(account: account, accessGroup: accessGroup)
    }

    /// Load without creating through the production Keychain store.
    func loadExistingKey(account: String, accessGroup: String?) throws -> Data? {
        try KeychainKeyStore(service: MootProductIdentity.Keychain.estateKeyService,
                             account: account, accessGroup: accessGroup).loadExistingKey()
    }

    /// Load an existing key with the production store's fix-it errors.
    func loadKey(account: String, accessGroup: String?) throws -> Data {
        try KeychainKeyStore(service: MootProductIdentity.Keychain.estateKeyService,
                             account: account, accessGroup: accessGroup).loadKey()
    }

    /// Mint with the no-directory call required by the Swift posture decision.
    func createFirstKey(account: String, accessGroup: String?) throws -> Data {
        try KeychainKeyStore(service: MootProductIdentity.Keychain.estateKeyService,
                             account: account, accessGroup: accessGroup).createFirstKey()
    }

    /// Store the relocation key without overwriting a live item.
    func storeKey(_ key: Data, account: String, accessGroup: String?) throws {
        try KeychainKeyStore(service: MootProductIdentity.Keychain.estateKeyService,
                             account: account, accessGroup: accessGroup).storeKey(key)
    }

    /// Delete through the production store, treating a missing item as success.
    func deleteKey(account: String, accessGroup: String?) throws {
        try KeychainKeyStore(service: MootProductIdentity.Keychain.estateKeyService,
                             account: account, accessGroup: accessGroup).deleteKey()
    }
}
#endif
