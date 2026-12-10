// HydrateRoundTripTestsSupport.swift
// Shared InMemory storage factory for the hydrate round-trip and composite schema suites.

import Testing
import Foundation
import SubstrateTypes
import EngramLib
import LocusKit
import SynapseKit
import CorpusKit
import CorpusKitProviders
import PersistenceKit
import PersistenceKitInMemory
import PersistenceKitSQLite
import PersistenceKitReplication
@testable import GeniusLocusKit

/// Create a fresh InMemory storage with a new estate UUID.
/// The storage is NOT pre-opened with a schema — the GLK lifecycle does that.
func makeInMemoryStorage() -> InMemoryStorage {
    InMemoryStorage(configuration: EstateConfiguration(
        estateID: UUID(),
        backend: .inMemory
    ))
}
