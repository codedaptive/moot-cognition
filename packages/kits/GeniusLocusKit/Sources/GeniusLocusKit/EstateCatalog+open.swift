// EstateCatalog+open.swift
//
// The writing and frozen opens, and the `--db <value>` selection they share.
// Part of the estate catalog; the overview is in EstateCatalog.swift.

import Foundation
import MootProductIdentity
import OSLog
import Synchronization

extension EstateCatalog {

    /// Load the catalog, creating it on first run: with no catalog file this
    /// writes it through `create()` (the configuration directory and
    /// `estatecatalog.json`). A frozen posture uses `openFrozen()`, which
    /// never writes.
    /// The one call every command uses to find its estate: `open(...).active`.
    ///
    /// Under the `MigrationFlatLayoutToCatalog` trait the open also adopts a
    /// pre-catalog flat estate into the default record's directory before
    /// returning, so no caller can open the default estate, and create an
    /// empty one at the catalog path, while an unadopted flat estate exists
    /// (see `FlatLayoutMigration`). When both layouts hold a database the
    /// open throws `EstateCatalogError.twoDefaultEstates` and moves no estate
    /// file; a first-run catalog file the open created before that check
    /// stays written.
    public static func open() throws -> EstateCatalog {
        let catalog: EstateCatalog
        if FileManager.default.fileExists(atPath: catalogURL.path) {
            catalog = try load()
        } else {
            catalog = try create()
        }
        #if GLK_MIGRATION_FLAT_LAYOUT_TO_CATALOG
        if let record = catalog.records.first(where: { $0.kind == .registered && $0.name == defaultName }),
           case .refused(let flat, let catalogDatabase) = try FlatLayoutMigration.run(
               configurationDirectory: configurationDirectory, into: record) {
            throw EstateCatalogError.twoDefaultEstates(flat: flat, catalog: catalogDatabase)
        }
        #endif
        return catalog
    }

    /// Open the catalog and make `--db <value>` the active estate for this
    /// invocation. The registered records are asked first, through
    /// `registeredRecord(selecting:)`: a registered name, or a path whose
    /// canonical `path/name/` is a registered record's directory, selects that
    /// record (S-139), so a registered estate always opens under its registered
    /// posture. Only a path no registered record owns attaches a transient
    /// record at `path/name/`. An unregistered name without a path is refused.
    /// The selection itself writes nothing: it only reorders or adds a record in
    /// the returned in-memory catalog. The `open()` it starts from does create
    /// the catalog file on a first run (and, under the
    /// `MigrationFlatLayoutToCatalog` trait, runs the flat-layout adoption);
    /// `openFrozen(selecting:)` makes the same selection and never writes.
    public static func open(selecting value: String) throws -> EstateCatalog {
        try open().selecting(value)
    }

    /// The read-only open for a frozen posture (S-215): it never writes, in
    /// any case: no catalog file, no directory, no Keychain change, no
    /// rename. With a catalog file present it loads it exactly as `open()`
    /// does. With no catalog file it returns the default catalog `create()`
    /// would write (default location `<configuration>/databases`, one
    /// registered record `default` at `<default location>/default`), held in
    /// memory and never saved. A frozen caller still refuses a missing estate
    ///
    /// Under the `MigrationFlatLayoutToCatalog` trait it does not run the
    /// flat-layout adoption that `open()` runs: a pre-catalog flat estate at
    /// the configuration directory stays where it is, and nothing is thrown
    /// for it.
    public static func openFrozen() throws -> EstateCatalog {
        if FileManager.default.fileExists(atPath: catalogURL.path) {
            return try load()
        }
        return initialCatalog()
    }

    /// The read-only twin of `open(selecting:)` for a frozen posture: the
    /// catalog `openFrozen()` returns, then the same in-memory selection
    /// `open(selecting:)` makes (a registered name or a registered record's
    /// directory first, then a transient attach at `path/name/` under the same
    /// manifest and symbolic link checks; an unregistered bare name is
    /// refused). It never writes and runs no flat-layout adoption.
    public static func openFrozen(selecting value: String) throws -> EstateCatalog {
        try openFrozen().selecting(value)
    }

    /// The selection `open(selecting:)` and `openFrozen(selecting:)` share:
    /// make `--db <value>` the active estate of this in-memory catalog. It
    /// reads a transient estate's manifest and checks its files, and writes
    /// nothing.
    private func selecting(_ value: String) throws -> EstateCatalog {
        var catalog = self
        let selector = try EstateSelector(value)
        // The lookup returns a record of this catalog, so equality finds the
        // element to move; the catalog an open returns holds registered
        // records only.
        if let registered = try catalog.registeredRecord(selecting: value),
           let index = catalog.records.firstIndex(of: registered) {
            let record = catalog.records.remove(at: index)
            catalog.records.insert(record, at: 0)
            return catalog
        }
        guard let directory = selector.directory else {
            throw EstateCatalogError.unregisteredWithoutPath(value)
        }
        let transient = EstateRecord(name: selector.name, directory: directory, kind: .transient)
        // A manifest left by an earlier run must describe THIS estate, carry
        // no unknown keys, and sit over regular files inside the directory;
        // otherwise the attach is refused before anything opens. The no-manifest
        // branch runs verifyFilesStayInside, which also refuses a linked estate
        // directory; readManifest runs the same check last.
        if FileManager.default.fileExists(atPath: transient.manifestURL.path) {
            _ = try Self.readManifest(of: transient)
        } else {
            try Self.verifyFilesStayInside(transient)
        }
        catalog.records.insert(transient, at: 0)
        return catalog
    }
}
