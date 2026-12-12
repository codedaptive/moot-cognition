// GovernorGraphAnalyticsTests.swift
//
// Tests for the AutonomicGovernor graph-analytics duty: the cadence gate, the
// `now` the handler receives, and the handler-error path. Each test's doc
// comment names its Rust twin (rust/tests/governor_graph_analytics_tests.rs),
// the K-289 parity contract `governor-duty-parity`.
//
// The graph-analytics handler runs as a tracked duty Task, so tick() returns
// before the handler does. A test that needs the handler to have run either
// polls an actor-held call log with a bounded loop, or calls stop(), which
// joins every duty the ticks spawned. Neither waits on a fixed wall-clock sleep.
// Each fired tick spawns its own duty Task, so a test that asserts call order
// waits for one call to land before the tick that fires the next.
//
// Fixture: every other cadence is Int.max (topology, pool reduce, centrality,
// preference, GC sweep) and the pool paths are nil. Vectors 1, 3 and 4 run over
// FakeGovernorSubstrate and open no estate; vectors 3 and 4 pass the 600 000 ms
// cadence explicitly. Vector 2 asserts the public init's default cadence, so it
// builds the governor through the public init over an in-memory estate, whose
// wired THETA retrain hook reports even when the estate is empty.
// Every tick test holds the shared Intellectus lock and joins duties inside it;
// over the fake no duty reaches an emitter.

import Foundation
import Testing
import GeniusLocusKit
import LocusKit
import PersistenceKit
import PersistenceKitInMemory
@testable import NeuronKit

/// Records every `now` the graph-analytics handler is called with, in call
/// order. Actor-isolated so the duty Task and the test share it without a race.
private actor GraphAnalyticsCallLog {
    private(set) var receivedNow: [Date] = []

    /// Appends the `now` the handler was called with.
    func record(_ now: Date) {
        receivedNow.append(now)
    }

    /// Number of handler calls recorded so far.
    func callCount() -> Int {
        receivedNow.count
    }
}

/// The error the failing handler throws (vector 4). The governor logs it and
/// the tick report never carries it, so no test inspects its contents.
private struct GraphAnalyticsHandlerFailure: Error {}

@Suite("AutonomicGovernor graph analytics duty (K-289 parity)", .serialized)
struct GovernorGraphAnalyticsTests {

    // MARK: - Infrastructure

    /// Opens an in-memory estate for the default-cadence vector.
    private func makeEstate() async throws -> (GeniusLocusKit, EstateHandle) {
        let kit = GeniusLocusKit()
        let owner = OwnerCredentials(ownerIdentifier: "governor-graph-analytics-test")
        let config = EstateConfiguration(estateID: UUID(), backend: .inMemory)
        let storage = InMemoryStorage(configuration: config)
        let now = Date(timeIntervalSince1970: 5_000_000)
        _ = try await LocusKit.Estate.create(storage: storage, owner: owner, now: now)
        let handle = try await kit.open(storage: storage, owner: owner, now: now)
        return (kit, handle)
    }

    /// Builds a governor with the graph-analytics cadence left at its default
    /// (`graphAnalyticsIntervalMs` is omitted from the call on purpose, so the
    /// init default of 600 000 ms is what runs). Every other cadence is Int.max
    /// and the pool paths are nil.
    private func makeDefaultCadenceGovernor(
        kit: GeniusLocusKit,
        handle: EstateHandle,
        graphAnalyticsHandler: (@Sendable (GeniusLocusKit, EstateHandle, Date) async throws -> Void)?
    ) -> AutonomicGovernor {
        AutonomicGovernor(
            kit: kit,
            handle: handle,
            baseTickMs: 0,
            graphCentralityIntervalMs: Int.max,
            preferenceIntervalMs: Int.max,
            topologyCadenceMs: Int.max,
            poolReduceCadenceMs: Int.max,
            topologyHandler: nil,
            topologyFingerprintLoader: nil,
            topologyGate: nil,
            graphAnalyticsHandler: graphAnalyticsHandler,
            poolDirectory: nil,
            poolTableArtifactURL: nil,
            gcSweepIntervalMs: Int.max
        )
    }

    /// Builds a governor over `fake` with the graph-analytics cadence at
    /// 600 000 ms, the value the default-cadence vector pins, passed explicitly.
    private func makeFakeGovernor(
        _ fake: FakeGovernorSubstrate,
        graphAnalytics: (@Sendable (Date) async throws -> Void)?
    ) -> AutonomicGovernor {
        fake.makeGovernor(graphAnalyticsIntervalMs: 600_000, graphAnalytics: graphAnalytics)
    }

    /// Polls `condition` until it holds or about five seconds pass, and returns
    /// whether it held. The poll only waits for a duty the test itself
    /// dispatched; the outcome is the condition, never the wall clock.
    private func waitUntil(_ condition: () async -> Bool) async -> Bool {
        for _ in 0..<500 {
            if await condition() { return true }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        return await condition()
    }

    private func makeCadenceGovernor(_ fake: FakeGovernorSubstrate) -> AutonomicGovernor {
        AutonomicGovernor(
            substrate: GovernorSubstrate(
                dreamingQueuePendingCount: { [queue = fake.queue] in await queue.pending },
                signalTick: { _ in },
                graphAnalytics: nil,
                graphCentralityScan: { _ in },
                preferenceScan: { _ in },
                topologySnapshot: nil,
                sweepStaleInFlightJobs: { _ in }),
            daemonSeams: GovernorDaemonSeams(
                dreamingReader: GovernorFakeDreamingReader(queue: fake.queue),
                dreamingSink: fake.dreamingSink,
                rewardSource: RecallTraceRewardSource(),
                dreamingPolicyStore: InMemoryDreamingPolicyStore(),
                growthProbe: nil,
                thetaRetrainHook: nil,
                maintenanceReader: GovernorFakeMaintenanceReader(),
                maintenanceSink: GovernorFakeMaintenanceSink(),
                maintenancePolicyStore: InMemoryMaintenancePolicyStore(),
                performanceHealthDuty: nil),
            hnswMaintenance: nil,
            baseTickMs: 0,
            graphAnalyticsIntervalMs: Int.max,
            // Five- and ten-minute cadences let the tests probe just before and at each boundary.
            graphCentralityIntervalMs: 600_000,
            preferenceIntervalMs: 600_000,
            topologyCadenceMs: 300_000,
            poolReduceCadenceMs: Int.max,
            topologyFingerprintLoader: nil,
            topologyGate: nil,
            poolDirectory: nil,
            poolTableArtifactURL: nil,
            gcSweepIntervalMs: Int.max,
            clock: { Date(timeIntervalSince1970: 5_000_000) },
            sessionIDSource: { "cadence-test" })
    }

    @Test
    func topologySnapshotFiresOnFirstTickAndHoldsUntilCadence() async throws {
        try await withSharedIntellectusLock {
            let gov = makeCadenceGovernor(FakeGovernorSubstrate())
            let t0 = Date(timeIntervalSince1970: 5_000_000)
            let first = await gov.tick(now: t0)
            let held = await gov.tick(now: t0.addingTimeInterval(299))
            let again = await gov.tick(now: t0.addingTimeInterval(300))
            #expect(first.topologySnapshotFired)
            #expect(!held.topologySnapshotFired)
            #expect(again.topologySnapshotFired)
            await gov.stop()
        }
    }

    @Test
    func graphCentralityFiresOnFirstTickAndHoldsUntilCadence() async throws {
        try await withSharedIntellectusLock {
            let gov = makeCadenceGovernor(FakeGovernorSubstrate())
            let t0 = Date(timeIntervalSince1970: 5_000_000)
            let first = await gov.tick(now: t0)
            let held = await gov.tick(now: t0.addingTimeInterval(599))
            let again = await gov.tick(now: t0.addingTimeInterval(600))
            #expect(first.graphCentralityFired)
            #expect(!held.graphCentralityFired)
            #expect(again.graphCentralityFired)
            await gov.stop()
        }
    }

    @Test
    func preferenceFiresOnFirstTickAndHoldsUntilCadence() async throws {
        try await withSharedIntellectusLock {
            let gov = makeCadenceGovernor(FakeGovernorSubstrate())
            let t0 = Date(timeIntervalSince1970: 5_000_000)
            let first = await gov.tick(now: t0)
            let held = await gov.tick(now: t0.addingTimeInterval(599))
            let again = await gov.tick(now: t0.addingTimeInterval(600))
            #expect(first.preferenceFired)
            #expect(!held.preferenceFired)
            #expect(again.preferenceFired)
            await gov.stop()
        }
    }

    // MARK: 1. first tick fires at cadence 0

    /// Rust twin: `graph_analytics_fired_on_first_tick`.
    @Test("first tick fires graph analytics at cadence 0 (graphAnalyticsFired true)")
    func graphAnalyticsFiredOnFirstTick() async throws {
        try await withSharedIntellectusLock {
            // Cadence 0 fires on every tick. No handler is installed: the gate
            // reports the cadence whether or not a handler exists.
            let gov = FakeGovernorSubstrate().makeGovernor(graphAnalyticsIntervalMs: 0)

            let report = await gov.tick(now: Date(timeIntervalSince1970: 4_000_000))

            #expect(report.graphAnalyticsFired == true,
                "the first tick must fire graph analytics (no last-fired marker yet)")
            await gov.stop()
        }
    }

    // MARK: 2. default cadence gates the second tick

    /// Rust twin: `graph_analytics_respects_interval`.
    // slow: running alone awaits the process's one-time EideticLib FDC load (EstateFDCWarmup, about 55 s) before opening the live estate
    @Test("default cadence fires on the first tick, holds at +1 s, and fires again at +600 s")
    func graphAnalyticsRespectsInterval() async throws {
        try await withWarmSharedEstateLock {
            let (kit, handle) = try await makeEstate()
            let gov = makeDefaultCadenceGovernor(kit: kit, handle: handle, graphAnalyticsHandler: nil)
            let t0 = Date(timeIntervalSince1970: 5_000_000)

            let first = await gov.tick(now: t0)
            #expect(first.graphAnalyticsFired == true,
                "the first tick must fire graph analytics")

            let held = await gov.tick(now: t0.addingTimeInterval(1))
            #expect(held.graphAnalyticsFired == false,
                "+1 s is inside the 600 000 ms default cadence, so the duty must hold")

            let again = await gov.tick(now: t0.addingTimeInterval(600))
            #expect(again.graphAnalyticsFired == true,
                "+600 s reaches the 600 000 ms default cadence, so the duty must fire again")
            await gov.stop()
        }
    }

    // MARK: 3. the handler receives the tick's injected now

    /// Rust twin: `graph_analytics_handler_receives_injected_now`.
    @Test("handler receives the injected now of each tick that fires it, and nothing else")
    func graphAnalyticsHandlerReceivesInjectedNow() async throws {
        try await withSharedIntellectusLock {
            let log = GraphAnalyticsCallLog()
            let gov = makeFakeGovernor(
                FakeGovernorSubstrate(),
                graphAnalytics: { now in await log.record(now) }
            )
            let t0 = Date(timeIntervalSince1970: 5_000_000)
            let t600 = t0.addingTimeInterval(600)

            do {
                _ = await gov.tick(now: t0)
                // The t0 and +600 s fires run in separate duty Tasks. Waiting for the
                // t0 call before the next fired tick fixes the order the log records.
                let firstCalled = await waitUntil { await log.callCount() >= 1 }
                try #require(firstCalled, "the handler must be called for the fired t0 tick")
                _ = await gov.tick(now: t0.addingTimeInterval(1))
                _ = await gov.tick(now: t600)
            } catch {
                await gov.stop()
                throw error
            }
            // stop() joins every duty the three ticks spawned, so the call log is
            // complete when it returns.
            await gov.stop()

            #expect(await log.receivedNow == [t0, t600],
                "the handler must receive each fired tick's own now, and no call for +1 s")
        }
    }

    // MARK: 4. a failing handler does not disturb the cadence

    /// Rust twin: `graph_analytics_handler_error_keeps_cadence`.
    @Test("a failing handler keeps the cadence: fires at t0 and +600 s, holds at +1 s")
    func graphAnalyticsHandlerErrorKeepsCadence() async throws {
        try await withSharedIntellectusLock {
            let log = GraphAnalyticsCallLog()
            let gov = makeFakeGovernor(
                FakeGovernorSubstrate(),
                graphAnalytics: { now in
                    await log.record(now)
                    throw GraphAnalyticsHandlerFailure()
                }
            )
            let t0 = Date(timeIntervalSince1970: 5_000_000)
            let t1 = t0.addingTimeInterval(1)
            let t600 = t0.addingTimeInterval(600)

            do {
                let first = await gov.tick(now: t0)
                #expect(first.graphAnalyticsFired == true,
                    "the first tick must fire graph analytics even though the handler will fail")
                // Wait for the duty to reach the handler, so "called once" is observed
                // at this point rather than assumed.
                let firstCalled = await waitUntil { await log.callCount() >= 1 }
                try #require(firstCalled, "the handler must be called for the fired t0 tick")
                #expect(await log.callCount() == 1,
                    "the handler must be called once after the first tick")

                let held = await gov.tick(now: t1)
                #expect(held.graphAnalyticsFired == false,
                    "+1 s is inside the cadence, so a failed run must not reset the marker")

                let again = await gov.tick(now: t600)
                #expect(again.graphAnalyticsFired == true,
                    "+600 s must fire again after the failed run")
                let secondCalled = await waitUntil { await log.callCount() >= 2 }
                try #require(secondCalled, "the handler must be called for the fired +600 s tick")
            } catch {
                await gov.stop()
                throw error
            }

            // stop() joins any duty still in flight. A call that should not have
            // happened at +1 s would appear here as a third entry.
            await gov.stop()
            #expect(await log.callCount() == 2,
                "the handler must be called exactly twice: at t0 and at +600 s")
            #expect(await log.receivedNow == [t0, t600],
                "the two calls must carry the t0 and +600 s instants")
        }
    }
}
