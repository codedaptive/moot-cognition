//! The 1.18 -> 1.19 posture-declaration stamp hop, seen through the offline chain.
//!
//! The hop is stamp-only: it writes the 1.19 format stamp and no data. Only
//! `mootx01 upgrade` reaches it, through `run_offline_migration_chain`. Every
//! gate here compares the stamp with the literal 1.19 and never with
//! `EstateFormatVersion::CURRENT`, so the gates fail on the stamp value even
//! when CURRENT moves without the chain change.
//!
//! Gates:
//!   G1. `CURRENT` is the literal 1.19.
//!   G2. A 1.18-stamped estate leaves the offline chain stamped 1.19, and every
//!       row of every table outside the format stamp table is unchanged.
//!   G3. A 1.17-stamped estate leaves the offline chain stamped 1.19. Its path
//!       runs the 1.17 -> 1.18 tombstone hop before the stamp hop.
//!   G4. A fresh provision is born stamped 1.19.

use std::collections::BTreeMap;
use std::collections::BTreeSet;
use std::sync::Arc;

use corpus_kit::EmbeddingModelConfig;
use corpus_kit_providers::default_ensemble;
use genius_locus_kit::coordinator::{EstateKind, EstateLifetime, EstateProvisionParams, SyncMode};
use genius_locus_kit::estate_format::{EstateFormatStore, EstateFormatVersion};
use genius_locus_kit::{EstateCoordinator, EstateHandle};
use genius_locus_kit_migrations::MigrationChainExt;
use locus_kit::drawer_store::DrawerStore;
use locus_kit::drawer_store_inmemory::InMemoryDrawerStore;
use locus_kit::estate_types::OwnerCredentials;
use persistence_kit::inmemory::InMemoryStorage;
use persistence_kit::Storage;
use uuid::Uuid;

const NOW: i64 = 1_790_500_000_000;
const OWNER: &str = "posture-declaration-stamp-owner";
/// The format stamp table. It is the only table a row snapshot leaves out.
const FORMAT_TABLE: &str = "glk_estate_format";

/// The stamp the 1.18 -> 1.19 hop must write, spelled out as a literal.
fn stamp_1_19() -> EstateFormatVersion {
    EstateFormatVersion { major: 1, minor: 19 }
}

fn read_stamp(storage: &Arc<dyn Storage>) -> Option<EstateFormatVersion> {
    EstateFormatStore::new(Arc::clone(storage))
        .read_if_present()
        .expect("read the estate format stamp")
}

fn stamp_format(storage: &Arc<dyn Storage>, version: EstateFormatVersion) {
    EstateFormatStore::new(Arc::clone(storage))
        .stamp(version, NOW)
        .expect("write the estate format stamp");
}

/// A fresh Glk estate on one in-memory storage, provisioned through the public
/// entry. Provisioning writes the format stamp it owns; a caller that needs an
/// older stamp writes it over the top with `stamp_format`.
fn provisioned_glk() -> (EstateCoordinator, EstateHandle, Arc<dyn Storage>) {
    let concrete = Arc::new(InMemoryStorage::with_estate(Uuid::new_v4()));
    // The classifier's token is taken before the drawer store opens on the storage.
    let new_database = match genius_locus_kit::estate_database_classifier::classify(concrete.as_ref()) {
        Ok(genius_locus_kit::EstateDatabaseState::New(token)) => token,
        other => panic!("a never-opened storage is new, got {other:?}"),
    };
    let store: Arc<dyn DrawerStore> = Arc::new(
        InMemoryDrawerStore::with_storage(Arc::clone(&concrete), NOW, None)
            .expect("in-memory drawer store"),
    );
    let storage: Arc<dyn Storage> = concrete;
    let params = EstateProvisionParams {
        estate_name: "Posture declaration stamp".to_string(),
        kind: EstateKind::Glk,
        zoom_window_low: 1,
        zoom_window_high: 10,
        framework_profile: "KnowledgeWork".to_string(),
        sync_mode: SyncMode::None,
        lifetime: EstateLifetime::Durable,
    };
    let mut coord = EstateCoordinator::new();
    let handle = coord
        .provision(
            new_database,
            store,
            Arc::clone(&storage),
            None,
            OwnerCredentials::new(OWNER),
            params,
            vec![EmbeddingModelConfig::Deterministic],
        )
        .expect("fresh Glk provision");
    (coord, handle, storage)
}

/// The tables the estate's own declarations name, less the format stamp table.
/// The composite carries LocusKit, the vector and claims ledgers, CorpusKit's
/// attached profile (which holds the corpus index state), grants, matrix,
/// derivations and workers. The preference table is opened beside it at
/// provision, so it is named separately.
fn non_format_tables() -> BTreeSet<String> {
    [
        genius_locus_kit::hydration::composite_schema(),
        genius_locus_kit::estate_preference_table::EstatePreferenceTable::schema_declaration(),
    ]
    .into_iter()
    .flat_map(|schema| schema.tables.into_iter().map(|table| table.name))
    .filter(|name| name.as_str() != FORMAT_TABLE)
    .collect()
}

/// Every row of every non-format table, as Debug text, sorted per table. A
/// `StorageRow` holds a `BTreeMap`, so its Debug text is stable across reads.
/// A table that cannot be read panics, which names the table.
fn non_format_rows(storage: &Arc<dyn Storage>) -> BTreeMap<String, Vec<String>> {
    let rows = storage.row_store();
    non_format_tables()
        .into_iter()
        .map(|table| {
            let mut texts: Vec<String> = rows
                .query(&table, None, &[], None, None)
                .unwrap_or_else(|error| panic!("snapshot of {table} failed: {error:?}"))
                .iter()
                .map(|row| format!("{row:?}"))
                .collect();
            texts.sort();
            (table, texts)
        })
        .collect()
}

/// G1. The format CURRENT is the 1.19 literal.
#[test]
fn current_format_is_the_literal_1_19() {
    assert_eq!(EstateFormatVersion::CURRENT, stamp_1_19(), "CURRENT must be 1.19");
}

/// G2. The offline chain takes a 1.18 estate to 1.19 and writes no data. The
/// stamp is checked first, so a missing hop fails on the stamp value.
#[cfg(feature = "migration-v1-18-to-v1-19")]
#[test]
// slow: provisioned_glk seeds hints through write_ssc_facts and eidetic_lib::lookup, and may wait for the once-per-process FDC load started in the background at estate open (first_capture_warmup.rs).
fn a_1_18_stamped_estate_ends_at_1_19_with_no_other_row_changed() {
    let (mut coord, handle, storage) = provisioned_glk();
    stamp_format(&storage, EstateFormatVersion::V1_18);
    let rows_before = non_format_rows(&storage);
    coord
        .run_offline_migration_chain(&handle, NOW, default_ensemble())
        .expect("the offline chain runs the 1.18 -> 1.19 stamp hop");
    assert_eq!(read_stamp(&storage), Some(stamp_1_19()), "the hop stamps 1.19");
    assert_eq!(
        non_format_rows(&storage),
        rows_before,
        "the stamp hop writes no row outside the format stamp table"
    );
}

/// G3. A 1.17 estate runs the tombstone hop, then the stamp hop, and ends at 1.19.
#[cfg(all(feature = "migration-v1-17-to-v1-18", feature = "migration-v1-18-to-v1-19"))]
#[test]
// slow: provisioned_glk seeds hints through write_ssc_facts and eidetic_lib::lookup, and may wait for the once-per-process FDC load started in the background at estate open (first_capture_warmup.rs).
fn a_1_17_stamped_estate_ends_at_1_19() {
    let (mut coord, handle, storage) = provisioned_glk();
    stamp_format(&storage, EstateFormatVersion::V1_17);
    coord
        .run_offline_migration_chain(&handle, NOW, default_ensemble())
        .expect("the offline chain runs the 1.17 -> 1.18 and 1.18 -> 1.19 hops");
    assert_eq!(read_stamp(&storage), Some(stamp_1_19()), "a 1.17 estate ends stamped 1.19");
}

/// G4. A fresh provision is born at 1.19. Its stamp is read straight from the
/// storage the provision was given.
#[test]
// slow: provisioned_glk seeds hints through write_ssc_facts and eidetic_lib::lookup, and may wait for the once-per-process FDC load started in the background at estate open (first_capture_warmup.rs).
fn a_fresh_provision_stamps_1_19() {
    let (_coord, _handle, storage) = provisioned_glk();
    assert_eq!(read_stamp(&storage), Some(stamp_1_19()), "a fresh provision is born at 1.19");
}
