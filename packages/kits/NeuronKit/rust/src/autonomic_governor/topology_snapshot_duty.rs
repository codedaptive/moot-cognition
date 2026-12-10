// autonomic_governor/topology_snapshot_duty.rs
//
// The `topology_snapshot_duty` function.
// Over 150 lines: one function.

use std::sync::{Arc, Mutex};
use genius_locus_kit::{EstateCoordinator, EstateHandle};
use crate::governor_topology_sink::GovernorTopologySink;

use super::{TopologyInputsToken, topology_containment::TopologyContainment};
use super::epoch_secs_to_iso8601::epoch_secs_to_iso8601;
use super::topology_drawer_inputs::topology_drawer_inputs;
use super::topology_tombstone_instants::topology_tombstone_instants;
use super::topology_tunnel_input::topology_tunnel_input;
use super::topology_snapshot_edge_json::topology_snapshot_edge_json;
use super::topology_snapshot_nodes_json::topology_snapshot_nodes_json;
use super::topology_snapshot_reads::topology_snapshot_reads;

/// Compute and write a topology snapshot to the stats store.
///
/// Pipeline: GeniusLocusKit coordinator reads (`topology_snapshot_reads`; the
/// coordinator lock is released before the analysis) → descriptor mapping (dead
/// drawers with no stamp each read their own audit trail, GLK `audit_trail`,
/// through `topology_tombstone_instants`, locking per row) →
/// `neuron_kit::topology_analysis::graph_topology` (Louvain + centrality, full
/// analysis) → wire-shape JSON with GLK's containment → snapshot write.
///
/// `estate_id` is the uppercase hyphenated estate UUID, used both as the snapshot
/// storage key and as the telemetry tag.
///
/// Dirty check: the inputs are reduced to a STABLE fingerprint BEFORE the math;
/// a matching fingerprint returns without projecting. The coordinate-frame
/// version is embedded in that fingerprint, so a frame bump becomes an automatic,
/// one-time estate-wide recalculation floor without loading the stored snapshot
/// on ordinary unchanged cadences. This keeps `generatedTs` meaning "when the
/// content or coordinate frame last changed". The fingerprint persists beside the snapshot, so the skip also holds across
/// a restart when `previous_fingerprint` was loaded from disk. Returns the
/// fingerprint to hold as governor state (`previous_fingerprint` is passed back
/// unchanged on read/write failure so a transient error does not force a
/// spurious recompute next cadence).
///
/// Errors are logged to stderr; the governor loop continues on failure.
pub(super) fn topology_snapshot_duty(
    estate_id: &str,
    now_epoch_secs: f64,
    sink: &dyn GovernorTopologySink,
    coord: &Arc<Mutex<EstateCoordinator>>,
    handle: &EstateHandle,
    previous_fingerprint: Option<String>,
) -> Option<String> {
    use crate::topology_analysis::{graph_topology, TopologyFactInput};

    let Some((drawers, tunnels, facts, tree)) = topology_snapshot_reads(coord, handle, estate_id) else {
        return previous_fingerprint;
    };

    let token = TopologyInputsToken::new(&drawers, &tunnels, &facts, &tree);
    let fingerprint = token.fingerprint();
    if previous_fingerprint.as_deref() == Some(fingerprint.as_str()) {
        return previous_fingerprint;
    }

    // Descriptor mapping. A drawer is dead when its state is tombstoned or it
    // carries a stamp; an unstamped one takes its instant from the audit log.
    let Some(instants) = topology_tombstone_instants(coord, handle, estate_id, &drawers) else {
        return previous_fingerprint;
    };
    let drawer_inputs = topology_drawer_inputs(&drawers, &instants);
    let tunnel_inputs: Vec<_> = tunnels.iter().map(topology_tunnel_input).collect();
    let fact_inputs: Vec<TopologyFactInput> = facts.iter()
        .map(|f| TopologyFactInput {
            subject: f.subject.clone(),
            source_drawer_id: f.source_drawer_id.clone(),
        })
        .collect();

    // One uppercase hyphenated estate UUID is both the VizGraph telemetry tag
    // and the snapshot storage key, matching Swift's uuidString and
    // AriaMcpKit's GET /api/graph lookup.
    let topo = graph_topology(&drawer_inputs, &tunnel_inputs, &fact_inputs, estate_id, now_epoch_secs);
    let previous_snapshot = sink.load_topology_snapshot(estate_id);
    let projection = crate::topology_projection::project(&topo, previous_snapshot.as_deref());

    // Wire-shape serialization. Field names are the snapshot wire contract;
    // moot-mgr's GraphNodePayload/GraphEdgePayload read it. Nodes are shaped by
    // `topology_snapshot_nodes_json`, edges by `topology_snapshot_edge_json`.
    let containment = TopologyContainment::build(&tree, &drawers);
    let nodes = topology_snapshot_nodes_json(&topo.nodes, &projection.nodes_by_id, &drawers, &facts, &containment);
    let edges: Vec<serde_json::Value> = topo.edges.iter().map(topology_snapshot_edge_json).collect();
    let raw_communities: std::collections::HashMap<i64, _> = topo.communities.iter()
        .map(|community| (community.id, community)).collect();
    let communities: Vec<serde_json::Value> = projection.communities.iter()
        .map(|c| serde_json::json!({
            "id": c.raw_id,
            "size": c.size,
            "dominantUdcCode": raw_communities.get(&c.raw_id)
                .map(|raw| raw.dominant_udc_code.as_str()).unwrap_or(""),
            "stableKey": c.stable_key,
            "x": c.point.x,
            "y": c.point.y,
            "z": c.point.z,
            "foldCount": c.fold_count,
            "representativeIds": c.representative_ids,
            "classificationPurity": c.classification_purity
        }))
        .collect();
    let folds: Vec<serde_json::Value> = projection.folds.iter().map(|fold| serde_json::json!({
        "stableKey": fold.stable_key,
        "communityKey": fold.community_key,
        "size": fold.size,
        "dominantUdcCode": fold.dominant_udc_code,
        "x": fold.point.x,
        "y": fold.point.y,
        "z": fold.point.z,
        "representativeIds": fold.representative_ids
    })).collect();
    let bridges: Vec<serde_json::Value> = projection.bridges.iter().map(|bridge| serde_json::json!({
        "level": bridge.level,
        "sourceKey": bridge.source_key,
        "targetKey": bridge.target_key,
        "edgeType": bridge.edge_type,
        "weight": bridge.weight,
        "edgeCount": bridge.edge_count
    })).collect();

    let generated_ts = epoch_secs_to_iso8601(now_epoch_secs as i64);
    let body = serde_json::json!({
        "nodes": nodes,
        "edges": edges,
        "structurePending": false,
        "communities": communities,
        "topologyVersion": 4,
        "coordinateFrameVersion": crate::topology_projection::COORDINATE_FRAME_VERSION,
        "folds": folds,
        "bridges": bridges,
        "wings": containment.wings, "rooms": containment.rooms, "chestGroups": containment.chest_groups,
        "generatedTs": generated_ts
    });
    let payload = serde_json::to_string(&body)
        .unwrap_or_else(|_| format!(
            r#"{{"nodes":[],"edges":[],"structurePending":true,"communities":[],"generatedTs":"{generated_ts}"}}"#));

    if let Err(e) = sink.write_topology_snapshot(estate_id, now_epoch_secs, &payload, &fingerprint) {
        eprintln!(
            "AutonomicGovernor: topology snapshot write failed for estate {estate_id}: {e}"
        );
        // Write failed: return the previous fingerprint so the next cadence recomputes.
        return previous_fingerprint;
    }
    Some(fingerprint)
}
