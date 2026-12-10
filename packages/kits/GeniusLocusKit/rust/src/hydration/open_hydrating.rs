// hydration/open_hydrating.rs — the hydrate sequence: rebuilds an in-memory estate from a
// durable storage.

use std::sync::Arc;

use locus_kit::{
    drawer_store::DrawerStore, drawer_store_inmemory::InMemoryDrawerStore, estate::Estate,
    estate_types::OwnerCredentials,
};
use persistence_kit::{inmemory::InMemoryStorage, replication, storage::Storage};
use crate::audit::EntryUUID;
use crate::matrix::MatrixTier;
use super::{
    composite_schema, feed_audit_log_from_estate, feed_synthetic_audit_entries, HydrateError,
    HydratedEstate,
};
/// Hydrate a fresh in-memory estate from a durable storage, returning the
/// opened `HydratedEstate`.
///
/// Performs the full hydrate sequence (the module-level comment numbers the
/// phases; the synthetic audit feed is the second feed of phase 4):
///   1. Schema open (composite GLK schema on both sides)
///   2. Row and audit snapshot via `replication::hydrate`
///   3. Estate open over the populated in-memory storage
///   4. Audit-log feed (all_drawers → audit_trail → bridge → UnifiedAuditLog;
///      then the synthetic `_storagekit_audit` feed)
///   5. MatrixTier::full_rebuild (both passes: F/O/C + T), always from the log
///
/// Registration with the coordinator is `EstateCoordinator::open_hydrating`.
///
/// # Arguments
///
/// - `in_memory`: A freshly-created `InMemoryStorage` (not yet opened).
/// - `durable`:   An already-open durable storage (SQLite or equivalent).
/// - `owner`:     Owner credentials forwarded to `Estate::open`.
/// - `now`:       Epoch milliseconds. Passed to `InMemoryDrawerStore::with_storage`,
///                which stamps the v1 manifest defaults (`created_at`,
///                `last_modified`) and seeds the HLC generator's physical time.
///
/// # Errors
///
/// - `HydrateError::Replication` if the schema gate fails or a storage error occurs.
/// - `HydrateError::Estate` if `Estate::open` fails.
/// - `HydrateError::AuditFeed` if audit-trail reading fails.
pub fn open_hydrating(
    in_memory: Arc<InMemoryStorage>,
    durable: &dyn Storage,
    owner: OwnerCredentials,
    now: i64,
) -> Result<HydratedEstate, HydrateError> {
    let schema = composite_schema();

    // Phase 1 — Schema open: register GLK composite version on both backends.
    in_memory
        .open(&schema)
        .map_err(|e| HydrateError::Replication(format!("{e:?}")))?;
    durable
        .open(&schema)
        .map_err(|e| HydrateError::Replication(format!("{e:?}")))?;

    // Phase 2 — Row and audit snapshot from durable into in_memory.
    replication::hydrate(in_memory.as_ref(), durable, &schema)
        .map_err(|e| HydrateError::Replication(format!("{e:?}")))?;

    // Phase 3 — Open DrawerStore and Estate over the populated in_memory.
    // DrawerStoreCore::new calls storage.open(locus_schema) — a no-op: the
    // LocusKit per-kit version is below the already-applied composite version
    // (the storage was advanced to the composite version in phase 1), so the
    // open does not re-create or downgrade anything.
    // Retain a handle to the backing storage before it is moved into the
    // DrawerStore — `Estate::open` consumes the DrawerStore Arc, so this clone is
    // the only surviving reference, and it is what the coordinator registers in
    // `storages[handle]`.
    let storage: Arc<dyn Storage> = in_memory.clone();
    let store = InMemoryDrawerStore::with_storage(in_memory, now, None)
        .map_err(|e| HydrateError::Estate(format!("{e:?}")))?;
    let store_arc: Arc<dyn DrawerStore> = Arc::new(store);
    store_arc.install_fact_derivation_acceptance_source(Some(Arc::new(
        crate::glk_fact_derivation_acceptance_source::GlkFactDerivationAcceptanceSource::new(Arc::clone(&storage)))));
    let estate = Estate::open(Arc::clone(&store_arc), owner)
        .map_err(|e| HydrateError::Estate(format!("{e:?}")))?;

    // Phase 4 — Audit-log feed, first feed: convert each drawer's audit trail
    // into UnifiedAuditEntry items. Bridge converts the substrate-level bitmap
    // snapshots into the GLK-level field-path entries required by MatrixTier.
    let mut unified_log = feed_audit_log_from_estate(&estate)
        .map_err(|e| HydrateError::AuditFeed(format!("{e:?}")))?;

    // Phase 4 — Second feed (synthetic): recover grant-lifecycle and
    // sensitivity-unlock entries directly from `_storagekit_audit`. Five of the
    // six synthetic verbs have no drawer backing them, so the per-drawer walk
    // above cannot reach them; without this feed a durably-written
    // grant/sensitivity entry would be dropped on every hydrate. Reads from
    // `storage` (the retained clone of the now-hydrated `in_memory` backend),
    // so this sees rows `replication::hydrate` already copied from `durable`
    // in phase 2.
    feed_synthetic_audit_entries(storage.as_ref(), &mut unified_log)
        .map_err(|e| HydrateError::AuditFeed(format!("{e:?}")))?;

    // Phase 5 — Matrix rebuild (full: both passes). Build the event_time map
    // (row_id → authored-in-world epoch ms) so the temporal (T) pass keys off
    // event_time, not the capture HLC — authored event time. event_time and the fold's
    // physical_time are both epoch-ms, so it flows through directly.
    // The row_id key mirrors bridge_audit_event's `EntryUUID(row_uuid.to_be_bytes())`.
    let event_times: std::collections::HashMap<EntryUUID, i64> = estate
        .all_drawers()
        .map_err(|e| HydrateError::AuditFeed(format!("{e:?}")))?
        .iter()
        .filter_map(|d| {
            uuid::Uuid::parse_str(&d.id)
                .ok()
                .map(|u| (EntryUUID(u.as_u128().to_be_bytes()), d.event_time))
        })
        .collect();
    let matrix_tier = MatrixTier::full_rebuild(&unified_log, &event_times);

    Ok(HydratedEstate {
        estate,
        recall_store: store_arc,
        unified_log,
        matrix_tier,
        storage,
    })
}
