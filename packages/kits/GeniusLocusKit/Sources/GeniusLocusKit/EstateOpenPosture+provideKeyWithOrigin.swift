// EstateOpenPosture+provideKeyWithOrigin.swift
//
// The key for an estate, with its origin. The rule is in EstateOpenPosture.swift.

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

    /// The 32-byte whole-database key for a registered record, with its origin:
    /// its existing key, or its FIRST key when none is stored and the file is not
    /// yet encrypted (an absent, empty or plaintext file: first setup, or the
    /// first-encryption path of `mootx01 upgrade`). An absent or empty file is
    /// refused with `encryptedManifestWithoutKey` when no key exists and its own
    /// manifest declares encryption, regardless of any ciphertext siblings. The
    /// manifest is read only for an absent or empty file after no key was found.
    /// A fresh create with no manifest still mints. A ciphertext file only ever
    /// gets its existing key; with none it throws `encryptedEstateKeyMissing`.
    /// Throws on any Keychain failure; never nil, never a plaintext fallback.
    /// It refuses an orphaned path (R-93) before any key call: an absent or zero-length
    /// file with its `.pre-encryption` aside present throws `Error.preEncryptionOrphan`, and no
    /// key is probed, read or created. It does not make the R-55 other-links check. Without
    /// the aside, a zero-length file with other links classifies ciphertext, so it gets only
    /// its existing key and nothing is created. With the aside present, the orphan refusal
    /// above takes that linked file first, and it throws `Error.preEncryptionOrphan`. Refusing
    /// the linked file is the open's duty (`resolveWithKeyOrigin`).
    ///
    /// The origin is `.minted` only when this call created the first key;
    /// every other path returns `.existing`.
    public static func provideKeyWithOrigin(for record: EstateRecord) throws -> (key: Data, origin: KeyOrigin) {
        #if canImport(Security) && canImport(PersistenceKitSQLite)
        return try provideKeyWithOrigin(for: record, custody: KeychainEstateKeyCustody())
        #else
        try refusePreEncryptionOrphan(record.databaseURL)
        throw Error.unsupportedPlatform
        #endif
    }

    #if canImport(Security) && canImport(PersistenceKitSQLite)
    /// Provide a catalog record's key and origin through the supplied custody.
    static func provideKeyWithOrigin(for record: EstateRecord, custody: any EstateKeyCustody = KeychainEstateKeyCustody()) throws -> (key: Data, origin: KeyOrigin) {
        try provideKeyWithOrigin(databaseURL: record.databaseURL, readManifest: { try manifestEncryption(record) }, custody: custody)
    }
    #endif

    /// `provideKeyWithOrigin(for:)` over a database URL, for estates that are not catalog records.
    /// `manifest` is the estate's own declaration, nil when absent.
    /// Refuses an orphaned path (R-93) first, before any key is probed, read or created.
    public static func provideKeyWithOrigin(databaseURL: URL, manifest: EstateManifest.Encryption?) throws
        -> (key: Data, origin: KeyOrigin)
    {
        #if canImport(Security) && canImport(PersistenceKitSQLite)
        return try provideKeyWithOrigin(databaseURL: databaseURL, manifest: manifest, custody: KeychainEstateKeyCustody())
        #else
        try refusePreEncryptionOrphan(databaseURL)
        throw Error.unsupportedPlatform
        #endif
    }

    #if canImport(Security) && canImport(PersistenceKitSQLite)
    /// Provide a database file's key and origin through the supplied custody.
    static func provideKeyWithOrigin(databaseURL: URL, manifest: EstateManifest.Encryption?, custody: any EstateKeyCustody = KeychainEstateKeyCustody()) throws
        -> (key: Data, origin: KeyOrigin)
    {
        try provideKeyWithOrigin(databaseURL: databaseURL, readManifest: { manifest }, custody: custody)
    }
    #endif

    #if canImport(Security) && canImport(PersistenceKitSQLite)
    /// Consult the manifest only for an absent or empty database after every existing-key lookup.
    private static func provideKeyWithOrigin(databaseURL: URL, readManifest: () throws -> EstateManifest.Encryption?,
                                            custody: any EstateKeyCustody = KeychainEstateKeyCustody()) throws
        -> (key: Data, origin: KeyOrigin)
    {
        try refusePreEncryptionOrphan(databaseURL)
        // An estate that is already ciphertext takes its EXISTING key only: a
        // first key made now could never open a file encrypted under another.
        let state = fileState(at: databaseURL)
        if state == .ciphertext {
            do {
                let key = try existingKey(databaseURL: databaseURL, custody: custody)
                return (key, .existing)
            } catch {
                throw Error.encryptedEstateKeyMissing(databaseURL: databaseURL, underlying: custodyDetail(error))
            }
        }
        let account = KeychainKeyStore.estateAccount(for: databaseURL)
        // Read-only probes first, in precedence order. Creating in the shared
        // group before probing the default group would create a second key for
        // an estate whose real key sits in the default group, and the estate
        // would then fail to open with a brand-new wrong key.
        for accessGroup in lookupAccessGroups {
            if let existing = try custody.probeExistingKey(account: account, accessGroup: accessGroup) {
                return (existing, .existing)
            }
        }
        // The final read `existingKey` makes, across every group this process
        // may reach: a key held in a group the probes do not name is still the
        // estate's key, and creating one in the mint group beside it would be
        // a second key (K-1).
        if let existing = try anyGroupKey(databaseURL: databaseURL, custody: custody) { return (existing, .existing) }
        // A manifest-first create left an absent or empty estate declaring
        // encryption without ever making its key. Its own declaration decides
        // the refusal; sibling ciphertext cannot hide it. Existing keys above win.
        if state == .absent || state == .empty, try readManifest() == .encrypted {
            throw Error.encryptedManifestWithoutKey(
                database: databaseURL,
                manifest: databaseURL.deletingLastPathComponent().appendingPathComponent(EstateCatalogNames.manifest))
        }
        // Nothing stored for this path and no refusal above: create the first
        // key (K-4) with the no-directory call. Without a manifest, ciphertext
        // siblings still do not block the Swift mint (R-102, point 1).
        do {
            let key: Data
            let origin: KeyOrigin
            do {
                key = try custody.createFirstKey(account: account, accessGroup: mintAccessGroup)
                origin = .minted
            } catch StorageError.duplicateKey(_, _) {
                // Another process created the first key between the probes and
                // the add (or a malformed item is there). That item is the
                // estate's key: load it, never make another (K-1). A malformed
                // item fails the load with its fix-it. The item was already held
                // when this call reached it, so the origin is `.existing`.
                key = try custody.loadKey(account: account, accessGroup: mintAccessGroup)
                origin = .existing
            }
            guard key.count == keyByteCount else { throw Error.malformedKey(count: key.count) }
            return (key, origin)
        } catch let error as Error {
            throw error
        } catch {
            throw Error.keychainUnavailable(custodyDetail(error))
        }
    }
    #endif
}
