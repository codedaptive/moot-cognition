// Flat-layout → catalog-layout adoption.
//
// Pre-catalog builds kept the one estate FLAT in the configuration directory
// (`~/Library/Application Support/<product>/estate.sqlite` and siblings). The
// estate catalog places the same estate at `<configuration>/databases/default/`
// and records it in `estatecatalog.json`. A machine upgraded across that line
// holds a populated flat estate that no catalog record names.
//
// Adoption runs INSIDE `EstateCatalog.open()`, the one call every opener of
// the default estate makes before it touches the database: the resident
// daemon, every `mootx01` command, `aria-mcp`, the app gateway and the
// maintainer tools all reach the catalog through it. That placement ensures
// no caller can create the catalog estate while an unadopted flat estate is
// present. The frozen opens (`EstateCatalog.openFrozen()` and
// `openFrozen(selecting:)`) never run it: a frozen posture writes nothing,
// creates no estate, and its caller refuses a missing estate itself.
//
// What `run` does:
//   1. Looks for the flat database at `<configuration>/estate.sqlite`. Absent
//      means nothing to do — a fresh install, or a machine already migrated.
//   2. Refuses when the flat database AND the record's database both exist.
//      Two estates claiming the default slot is never guessed at; nothing is
//      touched. `reclaimDefaultSlot` resolves the one case that is provable
//      (below).
//   3. Otherwise moves the estate's Keychain key to the account of the new
//      database path (`EstateOpenPosture.relocateKey`): the key is looked up
//      by a hash of the file's path, so an encrypted estate moved without its
//      key would fail closed on its next open. A plaintext estate has no key
//      and nothing moves. The key goes first so an interrupted run resumes
//      with the key already in place.
//   4. Then renames each flat file the estate owns into the record's
//      directory: the queue database and its WAL/SHM, the vectors sidecar,
//      the drain lease, the manifest and PID marker if a pre-catalog build
//      left them, the legacy `no-encrypt` marker, the main database's WAL and
//      SHM, and the main database LAST. Same volume, so each rename is atomic
//      and no bytes are copied.
//
// Why the main database moves last: a crash mid-move leaves the flat
// database in place with some siblings already across. The next run sees the
// flat database present and the record's database absent, so it resumes,
// skipping every sibling no longer at the source, and finishes with the
// database. Had the database moved first, a crash would leave its WAL behind
// at the old path and the next run would see nothing to do.
//
// Two openers at once: both see the flat database, both start the move, and
// the renames race. A rename whose source the other process already carried
// across fails with "no such file"; that failure is treated as "already
// moved" and the loop continues, so both processes finish with the same
// layout and neither reports an error for work the other did.
//
// The both-present case and `reclaimDefaultSlot`. A machine may hold a
// populated flat estate AND a catalog estate the daemon created on first
// open. That catalog estate is not empty: a
// registered serve seeds one charter hint drawer per default wing, and the
// encode pass may derive facts and tunnels from those hints. It holds no
// user content when it contains only the seeded charters and their derivatives.
// The check uses FIXED charter ids (`charterDrawerID(forWingIndex:)`): drawer
// ids and fact and tunnel source ids must be in that set, the diary must be
// empty, and only default wings' hint rooms may exist. It does not inspect
// the content of items bearing those ids. `proveSeededOnly` opens the estate through
// SQLite admission and a frozen LocusKit attach, never activating storage.
// It applies the manifest gate, refuses a rollback journal before opening,
// and uses only an existing key for ciphertext; absent or empty databases
// are refused without initialization. It checks the seeded-only criteria
// and closes. Under S-228 Q1, unchanged means the main file and any existing
// -wal stay byte-identical; an empty -wal or -shm may appear. A hot-journal
// rollback after the journal check is SQLite crash recovery, not a change
// by the proof.
//
// On proof, `reclaimDefaultSlot` retires the catalog estate's files AND its
// Keychain key (the key account is a hash of the database path; without
// disposing it `relocateKey` finds a key already at the destination and
// moves nothing, and the adopted estate comes up unreadable), then runs the
// move. Any drawer, fact, tunnel, diary entry or room outside the seeded set,
// or any failure to read the catalog estate, is a refusal; the operator
// decides. The reclaim is async because it reads through LocusKit's verbs,
// so it lives with the commands that own the daemon (`mootx01 install` and
// `mootx01 upgrade`), not in the synchronous open.
//
// What did NOT move: the Apple base directory
// (`MootProductIdentity.Storage.applicationSupportFolder`) is unchanged;
// only the layout inside it moved.
//
// The commands own the daemon. A flat estate has no PID marker, so the
// marker-based quiesce the other upgrade steps use cannot see the resident
// that serves it; `install` and `upgrade`
// ask `pending(configurationDirectory:)` BEFORE their catalog open and stop
// the launchd daemon unconditionally when it is true, because a flat estate
// at the configuration directory is by definition the resident's estate. The
// resident itself adopts on its own open when it is the first opener.
//
// Compiled under the `MigrationFlatLayoutToCatalog` trait, which the package
// enables by default and which every migration floor from 1.0 through 1.7
// also enables: every flat estate that ever shipped is at or below format
// 1.7. The define reaches this target and its tests; no separate capsule
// target exists because the open itself has to call the move.
//
// Retirement: raise the product's floor above 1.7, then delete
//   - FlatLayoutMigration.swift with its FlatLayoutMigration+*.swift extensions, and the
//     `GLK_MIGRATION_FLAT_LAYOUT_TO_CATALOG` block in
//     `EstateCatalog.open()`, the `twoDefaultEstates` catalog error, the
//     trait, its default-trait entry and the two defines
//     (`packages/kits/GeniusLocusKit/Package.swift`),
//   - `FlatLayoutMigrationTests.swift` beside the other GeniusLocusKit tests,
//   - `apps/mootx01/Sources/mootx01/Commands/FlatLayoutStep.swift`, the whole
//     file, and its call sites in `UpgradeCommand.run` and
//     `InstallCommand.handleExistingDatabase`, with the define in both
//     `apps/mootx01/Package*.swift` manifests.
// Nothing else in the product knows about the flat layout.

#if GLK_MIGRATION_FLAT_LAYOUT_TO_CATALOG

import Foundation
import LocusKit
import MootProductIdentity
import OSLog
import PersistenceKit
import PersistenceKitInMemory
import PersistenceKitSQLite

/// Moves a pre-catalog flat estate into its catalog record's directory.
public enum FlatLayoutMigration {

    static let logger = Logger(
        subsystem: MootProductIdentity.Logging.subsystem, category: "GeniusLocusKit")

    /// What one run did.
    public enum Outcome: Sendable, Equatable {
        /// No flat database at the configuration directory, or the record is
        /// not the registered default estate. Nothing touched.
        case nothingToMove
        /// The named files (basenames, in move order) now sit in the record's
        /// directory and no longer at the configuration directory.
        case moved(files: [String])
        /// Both the flat database and the record's database exist. Nothing
        /// touched; the operator decides which estate is the default.
        case refused(flat: URL, catalog: URL)
    }
}

#endif
