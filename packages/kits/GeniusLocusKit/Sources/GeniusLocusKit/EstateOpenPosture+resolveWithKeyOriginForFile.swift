// EstateOpenPosture+resolveWithKeyOriginForFile.swift
//
// The posture decision for an estate file that is not a catalog record.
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

    /// Resolve the posture for an estate file that is not a catalog record (the
    /// resident daemon's and the app container's estates). `registered` says
    /// whether this machine owns it and so may hold its key. `manifest` is the
    /// estate's own declaration, nil when absent; an encrypted declaration with
    /// an absent or empty database and no existing key refuses the first-key mint.
    ///
    /// Never prompts and never migrates: serve runs under launchd with no TTY.
    ///
    /// Two refusals run before anything else, harness builds included: the harness
    /// branch below may create a key file. A zero-length file with other links throws
    /// `Error.estateFileHasOtherLinks` (R-55, EstateEncryption Caller duty 9). An absent
    /// or zero-length canonical file with its `.pre-encryption` aside present throws
    /// `Error.preEncryptionOrphan` (R-93, EstateEncryption Caller duty 12). The R-55
    /// check runs first, then the orphan check.
    ///
    /// The third element is the key's origin (`KeyOrigin`). It is non-nil exactly
    /// when the posture is `.newEncrypted` or `.existingEncrypted`. Both plaintext
    /// postures carry nil, because a plaintext file never takes a key.
    public static func resolveWithKeyOrigin(databaseURL: URL, registered: Bool, manifest: EstateManifest.Encryption?) throws
        -> (encryption: EstateEncryptionConfig, posture: Posture, keyOrigin: KeyOrigin?)
    {
        #if canImport(Security) && canImport(PersistenceKitSQLite)
        return try resolveWithKeyOrigin(databaseURL: databaseURL, registered: registered,
                                        manifest: manifest, custody: KeychainEstateKeyCustody())
        #else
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
            let provided = try provideKeyWithOrigin(databaseURL: databaseURL, manifest: manifest)
            return (.fullDatabase(key: provided.key), .newEncrypted, provided.origin)
        case .ciphertext:
            // Already encrypted: load the EXISTING key only (see the header
            // comment of EstateOpenPosture.swift for why minting here would be
            // destructive). A key that is loaded is always `.existing`.
            do {
                let key = try existingKey(databaseURL: databaseURL)
                return (.fullDatabase(key: key), .existingEncrypted, .existing)
            } catch {
                throw Error.encryptedEstateKeyMissing(databaseURL: databaseURL, underlying: custodyDetail(error))
            }
        case .plaintext:
            return (.plaintext, .existingPlaintext, nil)
        }
        #endif
    }
}
