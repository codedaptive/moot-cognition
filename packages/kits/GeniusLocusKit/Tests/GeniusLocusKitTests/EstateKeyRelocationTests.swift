// EstateKeyRelocationTests.swift
// Key relocation follows the estate file, with isolated in-memory custody.

import Foundation
import LocusKitEstateFixture
import MootProductIdentity
import PersistenceKit
import Testing
@testable import GeniusLocusKit
#if canImport(Security)
import Security
import PersistenceKitSQLite
#endif
#if os(macOS) && canImport(LocalAuthentication)
import LocalAuthentication
#endif
import EstateEncryption   // the R-93 guard's MigrationError, and the harness key file the table's harness rows write

#if os(macOS) && canImport(Security) && canImport(LocalAuthentication)
/// Key relocation follows the file using isolated in-memory custody (S-324, R-326).
@Suite("EstateOpenPosture — key relocation", .serialized, .scratchDirectory)
struct EstateKeyRelocationTests {

    @Test("relocateKey moves the item to the new path's account once, then reports nothing to move")
    func relocationMovesTheKeyOnce() throws {
        let custody = InMemoryEstateKeyCustody()
        guard EstateOpenPosture.isKeyCustodyAvailable else { return }
        let base = TestScratch.directory
            .appendingPathComponent("estate-key-relocation-\(UUID().uuidString)", isDirectory: true)
        let old = base.appendingPathComponent("flat/estate.sqlite")
        let new = base.appendingPathComponent("databases/default/estate.sqlite")
        // No key anywhere: nothing to move, nothing minted.
        #expect(try EstateOpenPosture.relocateKey(from: old, to: new, custody: custody) == false)
        let key = try EstateOpenPosture.provideKey(databaseURL: old, manifest: nil, custody: custody)
        #expect(try EstateOpenPosture.relocateKey(from: old, to: new, custody: custody) == true)
        #expect(try EstateOpenPosture.existingKey(databaseURL: new, custody: custody) == key, "the same key bytes follow the file")
        #expect(throws: EstateOpenPosture.Error.self) { try EstateOpenPosture.existingKey(databaseURL: old, custody: custody) }
        // Second call: already at the new path.
        #expect(try EstateOpenPosture.relocateKey(from: old, to: new, custody: custody) == false)
        #expect(try EstateOpenPosture.existingKey(databaseURL: new, custody: custody) == key)
    }

    @Test("relocateKey never overwrites a key already at the new path")
    func relocationKeepsTheDestinationKey() throws {
        let custody = InMemoryEstateKeyCustody()
        guard EstateOpenPosture.isKeyCustodyAvailable else { return }
        let base = TestScratch.directory
            .appendingPathComponent("estate-key-relocation-\(UUID().uuidString)", isDirectory: true)
        let old = base.appendingPathComponent("a/estate.sqlite")
        let new = base.appendingPathComponent("b/estate.sqlite")
        let oldKey = try EstateOpenPosture.provideKey(databaseURL: old, manifest: nil, custody: custody)
        let newKey = try EstateOpenPosture.provideKey(databaseURL: new, manifest: nil, custody: custody)
        #expect(oldKey != newKey)
        #expect(try EstateOpenPosture.relocateKey(from: old, to: new, custody: custody) == false)
        #expect(try EstateOpenPosture.existingKey(databaseURL: new, custody: custody) == newKey)
        #expect(try EstateOpenPosture.existingKey(databaseURL: old, custody: custody) == oldKey, "the old item is left for the operator; nothing is deleted")
    }
}
#endif
