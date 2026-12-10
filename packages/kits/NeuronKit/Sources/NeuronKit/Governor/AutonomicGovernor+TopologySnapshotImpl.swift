// AutonomicGovernor+TopologySnapshotImpl.swift
// Over 150 lines: `topologySnapshotDutyImpl` is one function of about 180 lines, with the private helpers only it calls.
//
// The topology snapshot duty body of `AutonomicGovernor` (AutonomicGovernor+TopologySnapshot.swift), with its private timestamp and watermark helpers.

import Foundation
import GeniusLocusKit
import LatticeLib
import LocusKit
import OSLog
import SubstrateTypes

extension AutonomicGovernor {
    /// Body of `topologySnapshotDuty`. Internal so tests inject the substrate
    /// and reach the `afterInputsLoaded` seam through `@testable import`.
    ///
    /// `afterInputsLoaded` runs once every input has been read and before the
    /// fingerprint and watermark are produced, so a test can land a write inside
    /// the window the watermark must cover.
    static func topologySnapshotDutyImpl(
        substrate: GovernorGraphSubstrate,
        now: Date,
        previousFingerprint: String? = nil,
        previousSnapshot: Data? = nil,
        previousSnapshotLoader: (@Sendable () async -> Data?)? = nil,
        afterInputsLoaded: (@Sendable () async throws -> Void)? = nil,
        handler: @Sendable (String, Date, Data, String) async -> Void
    ) async throws -> TopologyInputsToken {
        // Cheap outer watermark: probe a composite topology-change
        // signature BEFORE loading the drawers, tunnels, facts and node tree — otherwise
        // an attacker who creates many KG facts (with long subjects) forces a
        // full load + O(n log n) sort every topology cadence when nothing changed.
        //
        // The signature is eleven comma-separated counts (audit, tunnel and KG-fact
        // counts, six tunnel review-state counts, then node and tombstoned-node
        // counts) that together detect drawer captures, standalone tunnel writes,
        // standalone KG-fact writes, tunnel review edits AND node writes (new node
        // rows, tombstoned nodes, revived chests). Drawer captures advance the audit count;
        // tunnel and KG-fact writes do NOT write audit events, so an audit-only
        // watermark would miss them and leave the snapshot stale.
        //
        // Only skips when a prior fingerprint exists (a snapshot has been
        // produced before). A stored bare-Int value compares unequal to the
        // composite string, which forces one load.
        //
        // The same signature is the watermark stored after a load, whether the
        // load recomputes the snapshot or finds the fingerprint unchanged. It is
        // read here, before the loads, so a write that lands during the loads is
        // not covered by the stored value and the next cadence loads again.
        //
        // The watermark is stored as "<topologyWatermarkShape>|<signature>". The
        // counts cannot see a change in the snapshot's own shape, so a watermark
        // written for an older shape (a bare signature, or another prefix) never
        // matches. The duty then loads once: it recomputes if the fingerprint
        // moved, and in either case stores the current form.
        // Paired opposite edits leave every count equal, so they skip: opposite
        // edits on two tunnels, or one node tombstoned while a tombstoned chest is
        // revived. In-place node rewrites such as updateMerkleRoot are not counted.
        let preLoadSig = (try? await substrate.topologyChangeSignature())
            .map { "\(topologyWatermarkShape)|\($0)" }
        if let previousFingerprint, let preLoadSig {
            let savedSig = try await substrate.meta(NeuronKitManifestKey.topologyCount)
            if savedSig == preLoadSig {
                return TopologyInputsToken(unchangedFingerprint: previousFingerprint)
            }
        }

        let allDrawerRows = try await substrate.allDrawers()
        let allTunnelRows = try await substrate.allTunnels()
        let kgFacts = try await substrate.recallKGFacts()
        let tree = try await substrate.estateNodeTree()
        try await afterInputsLoaded?()

        // Dirty check: compute the stable inputs fingerprint BEFORE the expensive
        // work. The fingerprint embeds the coordinate-frame version, so a frame
        // bump invalidates every old snapshot once without loading that large snapshot
        // on ordinary unchanged cadences. It remains stable across process launches,
        // so normal skips still hold across a restart.
        let token = TopologyInputsToken(drawers: allDrawerRows,
                                        tunnels: allTunnelRows,
                                        facts: kgFacts,
                                        tree: tree)
        if let previousFingerprint, token.fingerprint == previousFingerprint {
            if let preLoadSig {
                try? await substrate.setMeta(NeuronKitManifestKey.topologyCount, preLoadSig)
            }
            return token
        }
        var projectionBaseline = previousSnapshot
        if projectionBaseline == nil {
            projectionBaseline = await previousSnapshotLoader?()
        }

        // Tombstone instant resolution: prefer decoded tombstonedAt; fall back to
        // the row's own sealed audit trail's last `tombstone` event for rows with no
        // decoded stamp. A state-only tombstone carries none, so its instant comes
        // from the audit trail.
        func resolveTombstoneInstant(_ d: Drawer) async throws -> Date? {
            if let at = d.tombstonedAt { return at }
            let events = try await substrate.auditTrail(d.id)
            guard let event = events.last(where: { $0.verb == RowVerb.tombstone.rawValue })
            else { return nil }
            return Date(timeIntervalSince1970: Double(event.hlc.physicalTime) / 1000.0)
        }

        var drawerInputs: [TopologyDrawerInput] = []
        drawerInputs.reserveCapacity(allDrawerRows.count)
        for d in allDrawerRows {
            let dead = d.isTopologyDead
            drawerInputs.append(TopologyDrawerInput(
                id: d.id, udcCode: d.udcCode,
                filedAt: d.filedAt, eventTime: d.eventTime,
                tombstoned: dead,
                tombstonedAt: dead ? try await resolveTombstoneInstant(d) : nil,
                sensitivity: TopologyWireSpelling.sensitivity(d.adjectiveSensitivityReadUp)))
        }
        let tunnelInputs = allTunnelRows.map { t in
            TopologyTunnelInput(sourceDrawerId: t.sourceDrawerId,
                                targetDrawerId: t.targetDrawerId,
                                filedAt: t.filedAt, tombstonedAt: t.tombstonedAt,
                                kind: TopologyWireSpelling.kind(t.kind),
                                lifecycle: TopologyWireSpelling.lifecycle(t.lifecycle),
                                strength: TopologyWireSpelling.strength(t.strength),
                                contested: t.isContested, retired: t.isRetired, endorsed: t.isEndorsed,
                                sensitivity: TopologyWireSpelling.sensitivity(TopologyWireSpelling.readUp(t)))
        }
        let factInputs = kgFacts.map { f in
            TopologyFactInput(subject: f.subject, sourceDrawerID: f.sourceDrawerID)
        }

        // Pass the estate UUID and the caller-supplied `now`: VizGraph analytics
        // rows carry these as their estate tag and timestamp, so both must be set.
        let topo = NeuronKit.graphTopology(drawers: drawerInputs,
                                           tunnels: tunnelInputs,
                                           facts: factInputs,
                                           estate: substrate.estateUUID.uuidString,
                                           now: now)
        let projection = TopologyProjector.project(topo, previousSnapshot: projectionBaseline)

        let containment = TopologyContainment(tree: tree, drawers: allDrawerRows)
        let nodes = topologySnapshotNodes(topo, projection: projection, drawers: allDrawerRows,
                                          facts: kgFacts, containment: containment)
        let edges = topo.edges.map { e in
            TopologySnapshotEdge(
                source: e.source, target: e.target,
                edgeType: e.edgeType == "lattice" ? "nmf_bond" : e.edgeType,
                weight: e.weight,
                decayedWeight: e.weight,  // no decay at this layer; mirrors weight
                createdTs: e.createdTs,
                tombstonedTs: e.tombstonedTs,
                kind: e.kind, lifecycle: e.lifecycle, strength: e.strength,
                contested: e.contested, retired: e.retired, endorsed: e.endorsed,
                sensitivity: e.sensitivity)
        }
        let rawCommunities = Dictionary(uniqueKeysWithValues: topo.communities.map { ($0.id, $0) })
        let communities = projection.communities.map { c in
            TopologySnapshotCommunity(
                id: c.rawID, size: c.size,
                dominantUdcCode: rawCommunities[c.rawID]?.dominantUdcCode ?? "",
                stableKey: c.stableKey, x: c.x, y: c.y, z: c.z,
                foldCount: c.foldCount, representativeIds: c.representativeIDs,
                classificationPurity: c.classificationPurity)
        }
        let folds = projection.folds.map { f in
            TopologySnapshotFold(
                stableKey: f.stableKey, communityKey: f.communityKey,
                size: f.size, dominantUdcCode: f.dominantUdcCode,
                x: f.x, y: f.y, z: f.z,
                representativeIds: f.representativeIDs)
        }
        let bridges = projection.bridges.map { b in
            TopologySnapshotBridge(
                level: b.level, sourceKey: b.sourceKey, targetKey: b.targetKey,
                edgeType: b.edgeType, weight: b.weight, edgeCount: b.edgeCount)
        }

        // ISO-8601 generatedTs stamped with the injected `now` — never calls Date() here.
        let generatedTs = topologyISO8601(now)
        let payload = TopologySnapshotPayload(
            nodes: nodes,
            edges: edges,
            structurePending: false,
            communities: communities,
            // Payload format version 4. MOOT_MGR_SPEC serves a snapshot below version 3 only as a full snapshot.
            topologyVersion: 4,
            coordinateFrameVersion: TopologyProjector.coordinateFrameVersion,
            folds: folds,
            bridges: bridges,
            wings: containment.wings,
            rooms: containment.rooms,
            chestGroups: containment.chestGroups,
            generatedTs: generatedTs)

        // Deterministic encoding: JSONEncoder with sorted keys so two identical estates
        // at the same `now` produce byte-identical payloads.
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let body = try encoder.encode(payload)

        await handler(substrate.estateUUID.uuidString, now, body, token.fingerprint)
        // Persist the PRE-load signature (read before the loads, see the gate above)
        // so the next cadence can skip the full-estate load when nothing has changed.
        // A write that landed during the loads is not in this value, so the next
        // cadence sees a mismatch and loads again.
        if let preLoadSig {
            try? await substrate.setMeta(NeuronKitManifestKey.topologyCount, preLoadSig)
        }
        return token
    }

    /// Format a Date as ISO-8601 UTC with millisecond precision.
    ///
    /// Matches the format used throughout the wire protocol
    /// ("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'"). Injected `now` is the only clock
    /// source — never calls Date() here.
    private static func topologyISO8601(_ date: Date) -> String {
        // Initialised once via a lazy static let and never mutated after init,
        // so the shared DateFormatter is safe to read from any thread.
        topologyDateFormatter.string(from: date)
    }

    /// Prefix of the topology duty's stored watermark, naming the snapshot's
    /// shape. Bumping it forces one input load on every estate, even when no
    /// count moved; the snapshot is recomputed only when the inputs fingerprint
    /// also differs.
    private static let topologyWatermarkShape = "s3"

    private static let topologyDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")!
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'"
        return f
    }()
}
