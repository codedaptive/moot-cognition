// The upgrade's manifest fold on a fixture estate: exact copy, a kept table
// value, removed manifest rows, a no-op rerun, and an estate with nothing to
// fold.

use std::collections::BTreeMap;
use std::sync::Arc;

use genius_locus_kit::estate_preference_table::EstatePreferenceTable;
use genius_locus_kit::manifest_preference_fold::{self, ManifestPreferenceFoldReport};
use locus_kit::drawer_store::DrawerStore;
use locus_kit::drawer_store_inmemory::InMemoryDrawerStore;
use locus_kit::drawer_store_sqlite::SqliteDrawerStore;

use super::support::{sqlite_storage, stamp, LATER, NOW};

// ---------------------------------------------------------------------------
// The upgrade's manifest fold on a fixture estate
// ---------------------------------------------------------------------------

#[test]
fn the_fold_copies_exactly_keeps_a_table_value_removes_the_moved_rows_and_reruns_as_a_no_op() {
    // The estate's directory goes when the test ends, pass or panic.
    let dir = crate::scratch::ScratchDir::new("meta-fold");
    let path = dir.join("estate.sqlite");
    // The fixture: an estate whose manifest holds the preferences an older
    // build wrote there, one calibration key that stays, and one setting the
    // table already holds (written by this build before the upgrade).
    let old: BTreeMap<&str, &str> = BTreeMap::from([
        ("fact_extraction", "off"), ("consolidation", "off"), ("contradiction_sweep", "on"),
        ("cross_encoder_routing", "off"), ("maintenance", "off"), ("adaptive_recall", "on"),
        ("fact_extractor", "apple"), ("chest_contradiction_candidates", "on"), ("chest_recall_diversity", "off"),
        ("fact_confidence_floor", "1e-05"),
        ("modes_config", r#"{"coaching_calls":0,"sticky_enabled":false}"#),
        ("feature_preference.fact-extraction", r#"{"enabled" : false, "task_id":"fact-extraction"}"#),
        ("device_execution.phone.lattice-score", "{\"device_id\":\"phone\",\n \"task_id\":\"lattice-score\"}"),
    ]);
    {
        let store = SqliteDrawerStore::from_path(path.to_str().unwrap(), NOW, None, 5.0).unwrap();
        for (key, value) in &old {
            store.set_meta(key, value).unwrap();
        }
        store.set_meta("lane_weights", r#"{"bm25":1.5}"#).unwrap();
        EstatePreferenceTable::new(DrawerStore::storage(&store).unwrap()).set_setting("maintenance", "on", NOW).unwrap();
    }
    let storage = sqlite_storage(&path);
    let table = EstatePreferenceTable::new(Arc::clone(&storage));
    let first = manifest_preference_fold::run(storage.as_ref(), &table, LATER).unwrap();
    let all: Vec<String> = old.keys().map(|key| key.to_string()).collect();
    assert_eq!(first.found, all);
    assert_eq!(first.copied, all.iter().filter(|key| *key != "maintenance").cloned().collect::<Vec<_>>());
    for (key, value) in &old {
        if *key != "maintenance" {
            assert_eq!(table.setting(key).unwrap().as_deref(), Some(*value), "{key} copied exactly");
        }
    }
    assert_eq!(table.setting("maintenance").unwrap().as_deref(), Some("on"), "the table's own value is kept");
    assert_eq!(stamp(storage.as_ref(), "maintenance").as_deref(), Some("2026-09-21T14:13:20Z"));
    let manifest = locus_kit::manifest_rows::values(storage.as_ref(), &|_| true).unwrap();
    for key in old.keys() {
        assert!(!manifest.contains_key(*key), "{key} left the manifest");
    }
    assert_eq!(manifest.get("lane_weights").map(String::as_str), Some(r#"{"bm25":1.5}"#), "a calibration key stays");
    assert!(manifest.contains_key("estate_uuid"), "identity stays");

    let stamp_before = stamp(storage.as_ref(), "consolidation");
    let second = manifest_preference_fold::run(storage.as_ref(), &table, LATER + 600_000).unwrap();
    assert_eq!(second, ManifestPreferenceFoldReport::default());
    assert_eq!(stamp(storage.as_ref(), "consolidation"), stamp_before, "the second run writes nothing");
    drop(table);
    drop(storage);
}

#[test]
fn an_estate_with_nothing_to_fold_writes_nothing_not_even_the_table() {
    let store = InMemoryDrawerStore::new(NOW, None).unwrap();
    let storage = DrawerStore::storage(&store).unwrap();
    let table = EstatePreferenceTable::new(Arc::clone(&storage));
    assert_eq!(manifest_preference_fold::run(storage.as_ref(), &table, NOW).unwrap(), ManifestPreferenceFoldReport::default());
    assert!(!table.exists().unwrap());
}
