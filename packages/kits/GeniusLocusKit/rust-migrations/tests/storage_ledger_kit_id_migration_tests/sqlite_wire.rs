//! On a SQLite estate a pre-rename runtime left, the renamed store's ladder replays only
//! without the capsule.

// Per-test scratch directories removed on drop, pass or panic.
use crate::scratch;

use std::sync::Arc;

use genius_locus_kit::estate_format::{EstateFormatStore, EstateFormatVersion};
use genius_locus_kit::EstateCoordinator;
use genius_locus_kit_migrations::{StorageLedgerKitIdMigrationExt, STORAGE_LEDGER_KIT_ID_RENAMES};
use locus_kit::drawer_store::DrawerStore;
use locus_kit::estate_types::OwnerCredentials;
use persistence_kit::{SchemaDeclaration, Storage};

use super::support::NOW;

// ---------------------------------------------------------------------------
// §8 The renamed store opens the migrated estate without replaying
// ---------------------------------------------------------------------------

/// What the renamed store's open leaves behind on the fixture estate.
#[derive(Debug, PartialEq, Eq)]
struct VectorState {
    rows: usize,
    generation: i64,
    new_version: i32,
    old_version: i32,
}

/// Build a SQLite estate that a pre-rename runtime left behind: the vector
/// tables at their current layout, one `vectors` row at generation 3, and
/// the ledger row under the OLD id. Then (optionally) run the capsule, apply
/// the renamed store's schema, and report the `vectors` row count, that
/// row's generation, and the ledger versions under the NEW and the OLD id.
fn sqlite_vector_state_after_wire(migrate_first: bool) -> VectorState {
    use locus_kit::drawer_store_sqlite::SqliteDrawerStore;
    use persistence_kit::TypedValue;
    use std::collections::BTreeMap;

    let pairs = STORAGE_LEDGER_KIT_ID_RENAMES;
    // The estate's directory goes when the test ends, pass or panic.
    let dir = scratch::ScratchDir::new("mig15");
    let path = dir.join("estate.sqlite");
    let store = Arc::new(
        SqliteDrawerStore::from_path(&path.to_string_lossy(), NOW, None, 5.0)
            .expect("SqliteDrawerStore::from_path"),
    );
    let storage: Arc<dyn Storage> = store.storage().expect("storage");

    // The current vector layout, recorded under the pre-rename id.
    let current = synapsekit::VectorStore::schema_declaration();
    let legacy = SchemaDeclaration {
        kit_id: pairs.vector_store.from.to_string(),
        ..current.clone()
    };
    storage.migrate(&legacy).expect("legacy vector schema");
    let mut row: BTreeMap<String, TypedValue> = BTreeMap::new();
    row.insert("id".into(), TypedValue::Uuid(uuid::Uuid::new_v4()));
    row.insert("item_id".into(), TypedValue::Text("item-1".into()));
    row.insert("vector_index".into(), TypedValue::Int(0));
    row.insert("model_id".into(), TypedValue::Text("model-1".into()));
    row.insert("model_version".into(), TypedValue::Text("1".into()));
    row.insert("kind".into(), TypedValue::Int(0));
    row.insert("dim".into(), TypedValue::Int(4));
    row.insert("payload".into(), TypedValue::Blob(vec![0, 1, 2, 3]));
    row.insert("scale".into(), TypedValue::Null);
    row.insert("filed_at".into(), TypedValue::Timestamp(NOW));
    row.insert("ext".into(), TypedValue::Null);
    row.insert("generation".into(), TypedValue::Int(3));
    storage.row_store().insert("vectors", row).expect("insert vector row");
    EstateFormatStore::new(Arc::clone(&storage))
        .stamp(EstateFormatVersion::V1_4, NOW)
        .expect("stamp v1_4");

    let mut coord = EstateCoordinator::new();
    let handle = coord
        .open(
            Arc::clone(&store) as Arc<dyn DrawerStore>,
            OwnerCredentials::new("mig15-sqlite-owner"),
            0,
            100,
        )
        .expect("EstateCoordinator::open");
    if migrate_first {
        coord
            .run_storage_ledger_kit_id_migration(&handle, NOW)
            .expect("capsule");
    }
    // The renamed store's open: its ladder applied under the new id.
    storage.migrate(&current).expect("current vector schema");
    let vectors = storage
        .row_store()
        .query("vectors", None, &[], None, None)
        .expect("query vectors");
    let generation = match vectors.first().and_then(|r| r.values.get("generation")) {
        Some(TypedValue::Int(v)) => *v,
        _ => -1,
    };
    VectorState {
        rows: vectors.len(),
        generation,
        new_version: storage
            .current_schema_version_for(pairs.vector_store.to)
            .expect("ledger version (new id)"),
        old_version: storage
            .current_schema_version_for(pairs.vector_store.from)
            .expect("ledger version (old id)"),
    }
}

/// The vector ladder is applied by `storage.migrate(&VectorStore::
/// schema_declaration())` at wire time. On a SQLite estate whose ledger
/// still says `VectorKit`, that call finds no `SynapseKit` row and replays
/// from version 0 against the v6 layout: the v5→v6 step rebuilds `vectors`
/// through a copy table that resets every row's `generation` to 0 (a
/// shadow-generation row is folded into the serving generation), and the
/// ledger gains a duplicate row under the old id. After the capsule the row
/// is found at v6 and nothing runs.
#[test]
fn renamed_store_opens_migrated_sqlite_estate_without_replaying_its_ladder() {
    let v6 = synapsekit::VectorStore::schema_declaration().version;
    let migrated = sqlite_vector_state_after_wire(true);
    assert_eq!(
        migrated,
        VectorState { rows: 1, generation: 3, new_version: v6, old_version: 0 },
        "after the capsule the renamed store finds its row and runs nothing"
    );

    // Control: the same estate wired without the capsule replays. This is
    // the failure the capsule exists to prevent, observed.
    let replayed = sqlite_vector_state_after_wire(false);
    assert_eq!(
        replayed,
        VectorState { rows: 1, generation: 0, new_version: v6, old_version: v6 },
        "without the capsule the ladder replays: generation folded to 0, duplicate ledger row"
    );
}
