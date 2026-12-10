// EstateCatalog.swift
//
// The registry of estates: which estates exist, what they are called, and
// where each one lives. The registry operations store and retrieve records
// and never create, open, move or delete an estate's files. The manifest
// calls are the exception, and only for `estate.json`: `readManifest` reads
// it, `writeManifest` writes it and `removeManifest` deletes it. The catalog
// never opens an estate database.
//
// An estate is a self-contained directory. Two directories matter:
//
// - The configuration directory. Computed from the platform, never passed
//   in, never stored, never moved. `~/Library/Application Support/` never
//   changes; the product folder under it (`com.mootx01.ce`) is spelled
//   once in MootProductIdentity and nowhere else. It holds
//   `estatecatalog.json` and the other configuration files
//   for the life of the install. The catalog is always found there.
// - The default database location. Recorded inside `estatecatalog.json` as
//   an absolute path. On first run it is `<configuration>/databases`, so an
//   estate lives at `~/Library/Application Support/<identifier>/databases/
//   <estatename>/[estate files]`. Bare estate names resolve under it.
//   Changing it is `moveDefault`: every `<estatename>/[estate files]` moves
//   to the new base path and the old `databases` directory is removed, so
//   the configuration directory holds only configuration files. In this
//   version it refuses.
//
// Any other estate answers the question of where it is stored when it is
// registered, and may live on any volume.
//
// Two files, two scopes:
//
// - `estatecatalog.json` in the configuration directory: the registry, name
//   to directory, plus the default location. One per install.
// - `estate.json` inside every estate directory, registered or transient: the
//   estate's own manifest (`EstateManifest`): its name, the schema
//   and estate-format versions it was written at, its encryption posture,
//   when it was created. Everything about the estate lives with the estate,
//   so moving the directory moves all of it. Process markers (`estate.pid`)
//   live there too: "this estate is being served" is a fact about the estate.
//
// Every caller that needs an estate asks the catalog and takes the first
// record: the active estate is always at index zero. Nothing outside the
// catalog's files joins a filename onto an estate directory; `EstateRecord`'s
// computed properties are the only spelling of the estate's on-disk shape.
//
// Two kinds of record share the array. Registered records live in
// `estatecatalog.json`. Transient records come from a command line (`--db <value>`)
// for one invocation, are never written, and are forgotten at exit.
//
// A record also says which backend holds the estate's database. SQLite, the
// default, keeps `estate.sqlite` and its sidecars inside the directory.
// PostgreSQL keeps the database at a connection string recorded on the
// record; the directory then holds only the manifest and the process marker.
// The backend is a fact about where the estate is, so it lives in the
// catalog beside the directory, never in the environment.
//
// `--db <value>` and `register <value>` share one rule (`EstateSelector`):
// `<value>` splits into a path and a name, the name being the last component.
// A bare `~` or a leading `~/` is the process home; `~user` is a literal
// component (not expanded). `registeredRecord(selecting:)` answers whether a
// `<value>` names a registered estate, by name or by the canonical path of its
// directory, and `open(selecting:)` asks it first: a registered name, or a
// path that is a registered record's directory, selects that record. Any
// other path is a transient attach at `path/name/`. An unregistered name
// without a path is a format error: registering is a separate command,
// `--db` never registers.
//
// What each open writes: `open()` and `open(selecting:)` create the catalog
// file (and the configuration directory) on a first run, and under the
// `MigrationFlatLayoutToCatalog` trait run the flat-layout adoption.
// `openFrozen()` and `openFrozen(selecting:)`, the frozen posture's opens,
// never write: with no catalog file they return the first-run catalog in
// memory, and they run no adoption.
//
// This file holds the `EstateCatalog` type and its stored state. Its
// operations live in `EstateCatalog+<name>.swift`; the record, manifest,
// backend, names and error types each have their own file.

import Foundation
import MootProductIdentity
import OSLog
import Synchronization

// MARK: - EstateCatalog

/// Manages `estatecatalog.json`: create, read, update and delete the
/// registry records of estates. The registry operations never touch an
/// estate's files; the manifest calls are the exception: `writeManifest`
/// writes an estate's `estate.json` and `removeManifest` deletes it.
public struct EstateCatalog: Sendable, Equatable {

    /// The default database location, read from the file. Absolute. Bare
    /// estate names resolve under it. Changed only by `moveDefault`.
    public let defaultLocation: URL

    /// The registered estates. Index zero is the active estate.
    public internal(set) var records: [EstateRecord]

    /// The stored `mounted` list: registered names in mount order, no
    /// repeats. It may name the current default (after an activate); the
    /// default is mounted whether or not it is listed, so `mounted` puts it
    /// first and drops it from the rest.
    var mountedNames: [String] = []

    /// The active estate: index zero.
    public var active: EstateRecord { records[0] }

    /// Where an estate lands when named without a path: `<default location>/<name>`.
    public func directory(forBareName name: String) -> URL {
        defaultLocation.appendingPathComponent(name, isDirectory: true).standardizedFileURL
    }
}
