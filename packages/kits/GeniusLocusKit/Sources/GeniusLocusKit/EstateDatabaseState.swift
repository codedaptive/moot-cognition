// EstateDatabaseState.swift
//
// S-195's states of an estate database (EstateDatabaseClassifier.swift).

import Foundation
import PersistenceKit

/// S-195's states of a database, read before any store opens on it.
public enum EstateDatabaseState: Sendable, Equatable {
    /// An empty PostgreSQL or InMemory database: a storage that holds no
    /// table. SQLite's new state is `sqliteFile(at:)`'s token, read from the
    /// path, never a state of a built storage.
    case new(NewEstateDatabase)
    /// No PersistenceKit ledger in a SQLite storage, or in a PostgreSQL or
    /// InMemory storage that holds tables. It is refused, never created over
    /// (S-234 R-1).
    case notAnEstate
    /// The ledger exists and the `glk_estate_format` row does not: an
    /// initialized database whose stamp is missing. Refused, never stamped;
    /// `mootx01 upgrade` recovers it.
    case migrationRequired
    /// Any stamp. The caller compares it with `EstateFormatVersion.current`.
    case stamped(EstateFormatVersion)
}
