// EstateOpenPosture+resolveWithKeyOrigin.swift
//
// The posture decision for a catalog record, and the record's manifest declaration.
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

    /// Resolve the posture for a catalog record. The record's kind decides
    /// whether a Keychain key may exist at all, and its manifest, when present,
    /// carries the plaintext declaration made at create.
    ///
    /// The manifest read is the catalog's gate: a present manifest that the
    /// catalog refuses, a linked estate directory, or a symbolic link among the
    /// estate files throws `Error.manifestRefused` instead of resolving as
    /// "declares nothing". An absent manifest declares nothing (the encrypted
    /// default); the directory must not be a link, and the files must be
    /// regular files inside it.
    ///
    /// The third element is the key's origin. It is non-nil exactly for
    /// `.newEncrypted` and `.existingEncrypted`, and nil for both plaintext postures.
    public static func resolveWithKeyOrigin(for record: EstateRecord) throws
        -> (encryption: EstateEncryptionConfig, posture: Posture, keyOrigin: KeyOrigin?)
    {
        #if canImport(Security) && canImport(PersistenceKitSQLite)
        return try resolveWithKeyOrigin(for: record, custody: KeychainEstateKeyCustody())
        #else
        guard case .sqlite = record.backend else {
            throw Error.backendHasNoDatabaseFile(name: record.name, backend: record.backend.kindName)
        }
        let manifest = try manifestEncryption(record)
        return try resolveWithKeyOrigin(databaseURL: record.databaseURL,
                                        registered: record.kind == .registered,
                                        manifest: manifest)
        #endif
    }

    #if canImport(Security) && canImport(PersistenceKitSQLite)
    /// Resolve a catalog record and its key origin through the supplied custody.
    static func resolveWithKeyOrigin(for record: EstateRecord, custody: any EstateKeyCustody = KeychainEstateKeyCustody()) throws
        -> (encryption: EstateEncryptionConfig, posture: Posture, keyOrigin: KeyOrigin?)
    {
        guard case .sqlite = record.backend else {
            throw Error.backendHasNoDatabaseFile(name: record.name, backend: record.backend.kindName)
        }
        let manifest = try manifestEncryption(record)
        return try resolveWithKeyOrigin(databaseURL: record.databaseURL,
                                        registered: record.kind == .registered,
                                        manifest: manifest, custody: custody)
    }
    #endif

    /// The record's own encryption declaration, nil when its manifest is absent,
    /// or `Error.manifestRefused` when the catalog refuses it or the files beside it.
    static func manifestEncryption(_ record: EstateRecord) throws -> EstateManifest.Encryption? {
        do {
            if FileManager.default.fileExists(atPath: record.manifestURL.path) {
                return try EstateCatalog.readManifest(of: record).encryption
            }
            try EstateCatalog.verifyFilesStayInside(record)
            return nil
        } catch let error as EstateCatalogError {
            throw Error.manifestRefused(error)
        }
    }
}
