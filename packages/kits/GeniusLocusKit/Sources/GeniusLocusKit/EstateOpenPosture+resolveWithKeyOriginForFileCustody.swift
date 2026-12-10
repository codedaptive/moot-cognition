// EstateOpenPosture+resolveWithKeyOriginForFileCustody.swift
//
// The posture decision for an estate file through a supplied key custody.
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

    #if canImport(Security) && canImport(PersistenceKitSQLite)
    /// Resolve a database file and its key origin through the supplied custody.
    static func resolveWithKeyOrigin(databaseURL: URL, registered: Bool, manifest: EstateManifest.Encryption?,
                                        custody: any EstateKeyCustody = KeychainEstateKeyCustody()) throws
        -> (encryption: EstateEncryptionConfig, posture: Posture, keyOrigin: KeyOrigin?)
    {
        if isEmptyFileWithOtherLinks(databaseURL) {
            throw Error.estateFileHasOtherLinks(databaseURL: databaseURL)
        }
        try refusePreEncryptionOrphan(databaseURL)
        #if MOOTX01_HARNESS_KEYFILE
        // HARNESS BUILDS ONLY — absent from every shipping binary. The benchmark
        // harness serves databases it converted moments earlier and deletes
        // minutes later. The install key file beside the database is consulted
        // BEFORE the Keychain and before the record's kind, so a harness run never
        // reaches Keychain custody on any branch and may serve a converted transient
        // estate. The file's state and the manifest's declaration still decide as
        // they do below: a declared-plaintext estate is created plaintext, key file or not.
        //
        // The origin here is `.existing`, meaning custody was found at the key
        // path. This branch loads nothing from the Keychain, and the harness pair
        // (`harnessInstallKey`) is what reads the key file. That pair creates a
        // key only if the entry vanished between its occupancy check and its own
        // lstat; this origin does not tell that race apart from a found key.
        if let key = try harnessInstallKey(for: databaseURL) {
            switch fileState(at: databaseURL) {
            case .plaintext: return (.plaintext, .existingPlaintext, nil)
            case .ciphertext: return (.fullDatabase(key: key), .existingEncrypted, .existing)
            case .absent, .empty:
                if manifest == .plaintext { return (.plaintext, .newPlaintextDeclared, nil) }
                return (.fullDatabase(key: key), .newEncrypted, .existing)
            }
        }
        #endif

        if !registered {
            // Transient: plaintext, never a Keychain key. Ciphertext is refused
            // rather than guessed at, whether or not a key exists for the path:
            // a transient estate has no custody to use one with.
            switch fileState(at: databaseURL) {
            case .absent, .empty: return (.plaintext, .newPlaintextDeclared, nil)
            case .plaintext: return (.plaintext, .existingPlaintext, nil)
            case .ciphertext:
                throw Error.encryptedEstateKeyMissing(
                    databaseURL: databaseURL,
                    underlying: "transient estates cannot hold a Keychain key; only a registered estate may be encrypted")
            }
        }

        switch fileState(at: databaseURL) {
        case .absent, .empty:
            // A zero-length file holds no data and SQLite opens it as a fresh
            // database, so it is a NEW estate exactly as an absent one.
            if manifest == .plaintext {
                // The manifest recorded the plaintext choice at install or
                // `db create`; honour it rather than encrypting behind the
                // user's back. Reversible through `mootx01 upgrade`.
                return (.plaintext, .newPlaintextDeclared, nil)
            }
            // The origin is whatever `provideKeyWithOrigin` reports: `.minted`
            // only when this call created the first key, `.existing` otherwise.
            let provided = try provideKeyWithOrigin(databaseURL: databaseURL, manifest: manifest, custody: custody)
            return (.fullDatabase(key: provided.key), .newEncrypted, provided.origin)
        case .ciphertext:
            // Already encrypted: load the EXISTING key only (see the header
            // comment of EstateOpenPosture.swift for why minting here would be
            // destructive). A key that is loaded is always `.existing`.
            do {
                let key = try existingKey(databaseURL: databaseURL, custody: custody)
                return (.fullDatabase(key: key), .existingEncrypted, .existing)
            } catch {
                throw Error.encryptedEstateKeyMissing(databaseURL: databaseURL, underlying: custodyDetail(error))
            }
        case .plaintext:
            return (.plaintext, .existingPlaintext, nil)
        }
    }
    #endif
}
