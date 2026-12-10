// EstateOpenPosture+Posture.swift
//
// Which branch of the open rule an open took.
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

    /// Which branch of the rule an open took, so a caller can log it.
    public enum Posture: Equatable, Sendable {
        /// No file yet: a key was provisioned and the estate will be created encrypted.
        case newEncrypted
        /// No file yet and the manifest declares plaintext: created plaintext.
        /// Reversible through `mootx01 upgrade`.
        case newPlaintextDeclared
        /// The file is already encrypted and its existing key was loaded.
        case existingEncrypted
        /// The file is plaintext and stays plaintext.
        case existingPlaintext
    }
}
