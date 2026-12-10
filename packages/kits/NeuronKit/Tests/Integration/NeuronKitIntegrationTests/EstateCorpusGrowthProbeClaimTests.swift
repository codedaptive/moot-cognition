// Rust twins: alpha_retrain_duty_claim_tests.rs
// (alpha_retrain_skips_when_claim_lease_held_elsewhere,
// alpha_retrain_enqueue_refusal_reports_error_and_retains_debt) and
// completed_alpha_retrain_settles_retrain_census.
import Dispatch
import Foundation
import QueueKit
import SubstrateTypes
import Testing
@testable import GeniusLocusKit
import NeuronKit

@Suite("Estate ALPHA corpus growth retrain duty claim")
struct EstateCorpusGrowthProbeClaimTests {
    // No Rust twin: a Rust governor tick on a closed handle cannot reach the
    // ALPHA growth probe (close drops the estate's dreaming queue and corpus),
    // and the retrain duty itself is crate-private.
    @Test
    func alphaRetrainStaleHandle() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let (kit, handle, now) = try await makeRetrainOwedEstate(root: root)
        try await kit.close(handle)
        do {
            _ = try await EstateCorpusGrowthProbe(handle: handle, kit: kit).reindex(now: now)
            Issue.record("expected estateNotOpen")
        } catch GeniusLocusKitError.estateNotOpen(let estateUUID) {
            #expect(estateUUID == handle.estateUUID)
        } catch {
            Issue.record("expected estateNotOpen, got \(error)")
        }
        let reopened = try await reopenRetrainEstate(root: root, kit: kit, now: now)
        #expect(try await kit.basisRetrainOwed(for: reopened))
        try await kit.close(reopened)
    }

    @Test(arguments: [
        ("leaseHeld", false, true),
        ("normal", true, false),
    ])
    func reindex(testCase: (String, Bool, Bool)) async throws {
        let (caseName, expectedCompleted, expectedOwed) = testCase
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let (kit, handle, now) = try await makeRetrainOwedEstate(root: root)

        let lease = DrainLease(directory: root, stream: "duty-claim-retrain-basis", instanceToken: "foreign-holder")
        let heartbeatQueue = DispatchQueue(label: "alpha-retrain-claim-heartbeat")
        let timer = DispatchSource.makeTimerSource(queue: heartbeatQueue)
        if caseName == "leaseHeld" {
            try #require(lease.tryAcquire(now: Date()))
            timer.schedule(deadline: .now(), repeating: .seconds(1))
            timer.setEventHandler { lease.heartbeat(now: Date()) }
        }
        timer.resume()
        defer {
            timer.cancel()
            heartbeatQueue.sync {}
            if caseName == "leaseHeld" { lease.release() }
        }

        let probe = EstateCorpusGrowthProbe(handle: handle, kit: kit)
        let completed = try await probe.reindex(now: now)
        #expect(completed == expectedCompleted)
        #expect(try await kit.basisRetrainOwed(for: handle) == expectedOwed)
        try await kit.close(handle)
    }

    @Test
    func alphaReindexEnqueueRefusal() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let (kit, handle, now) = try await makeRetrainOwedEstate(root: root)
        try await kit.setDreamingHLCForTesting(
            HLCGenerator(nodeID: 1, lastPhysical: Int64.max, lastLogical: Int32.max), for: handle)

        let probe = EstateCorpusGrowthProbe(handle: handle, kit: kit)
        do {
            _ = try await probe.reindex(now: now)
            Issue.record("expected counterExhausted")
        } catch GeniusLocusKitError.counterExhausted {
        }
        #expect(try await kit.basisRetrainOwed(for: handle))
        try await kit.close(handle)
    }
}

