// FinisherWALBoundTests.swift
//
// The `mootx01 drain` finisher's heavy duties each find work on a SQLite GLK
// estate under the lowered duty checkpoint bound. The sampled WAL peak of the
// same run is the validation suite `FinisherWALPeakTests`.
//
// Twin of GLK Rust `rust/tests/integration/finisher_wal_bound_tests.rs`.

import Foundation
import GeniusLocusKitTestSupport
import Testing
@testable import GeniusLocusKit

@Suite("Finisher WAL bound")
struct FinisherWALBoundTests {

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// The finisher's heavy stages run in its order (`runFinisherStages`)
    /// under the duty checkpoint bound of 1,000 pages, lowered through the
    /// test seam after the span drain. The TRUNCATE pre-step leaves the estate
    /// and queue logs empty, and the re-bin, the sweep and the retrain each pay
    /// at least one unit. Twin of Rust
    /// `finisher_duties_each_have_work_under_the_bound`.
    @Test("the finisher's rebuild, re-bin, sweep and retrain each have work under the checkpoint bound")
    func finisherDutiesEachHaveWorkUnderTheBound() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("finisher-wal-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        // One room of 501 drawers: one past the chest capacity (500), so the
        // re-bin has work, and the sweep scores what it leaves.
        let (kit, handle) = try await openDrainEstate(root, drawers: 501, rooms: 1, now: Self.now)
        let paid = try await runFinisherStages(kit, handle, root: root, boundPages: 1_000, now: Self.now) {
            for name in ["estate.sqlite-wal", "estate.queue.sqlite-wal"] {
                let size = try FileManager.default.attributesOfItem(
                    atPath: root.appendingPathComponent(name).path)[.size] as? Int64
                #expect(size == 0, "\(name) holds \(String(describing: size)) bytes after the TRUNCATE pre-step")
            }
        }

        #expect(paid.values.allSatisfy { $0 > 0 } && paid.count == 3, "every stage had work: \(paid)")
        try await kit.close(handle)
    }
}
