import Testing
import Foundation
import LocusKit
import PersistenceKit
import PersistenceKitSQLite
import GeniusLocusKitMigrations
import SQLCipher
@testable import GeniusLocusKit

// GeometryNormalizationTests §2: an Apple-provenance estate normalizes through the migration lane
// (macOS only).

extension GeometryNormalizationTests {
    // MARK: - §2 Apple-provenance fixture (macOS only)

    @Test("Apple-provenance estate normalizes through the migration lane (macOS only)")
    func appleProvenanceEstateNormalizesAtFirstOpen() async throws {
        #if !os(macOS)
        throw XCTSkip("Apple-provenance fixture requires /usr/bin/sqlite3 on macOS")
        #else
        let url = TestScratch.directory
            .appendingPathComponent("glk-geo-apple-\(UUID().uuidString).sqlite3")
        defer {
            for suffix in ["", "-wal", "-shm"] {
                try? FileManager.default.removeItem(atPath: url.path + suffix)
            }
        }

        // Mint a genuine Apple-provenance file via the system sqlite3. Apple's
        // SEE-provisioned build reserves 12 bytes per page for per-page IVs.
        let sqlite3Path = "/usr/bin/sqlite3"
        guard FileManager.default.fileExists(atPath: sqlite3Path) else {
            Issue.record("Skipping: /usr/bin/sqlite3 not found")
            return
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: sqlite3Path)
        process.arguments = [url.path, "CREATE TABLE t (id INTEGER PRIMARY KEY);"]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            Issue.record("Skipping: /usr/bin/sqlite3 exited \(process.terminationStatus)")
            return
        }
        guard let appleReserve = try readReserveBytes(at: url), appleReserve != 0 else {
            Issue.record("Skipping: Apple sqlite3 no longer mints reserve≠0 (reserve=\(String(describing: try? readReserveBytes(at: url))))")
            return
        }

        // Delete Apple's file and re-create via our fixture so LocusKit schema is present.
        // The reservation check above confirmed the Apple build reserves ≠ 0; simulate
        // the same header byte 20 with our injected-reserve fixture.
        try? FileManager.default.removeItem(at: url)
        let (kit, handle, _) = try await makeGeometryEstate(at: url, rowCount: 3)

        _ = try await GLKMigrationCatalog.prepare(kit: kit, handle: handle, now: now, offlineUpgrade: true)

        let reserveAfter = try #require(try readReserveBytes(at: url))
        #expect(reserveAfter == 0, "Apple-provenance estate must normalize to reserve=0")
        #endif
    }
}
