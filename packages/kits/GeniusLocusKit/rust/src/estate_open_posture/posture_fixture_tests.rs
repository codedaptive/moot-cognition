// Tests of the decision table against the shared fixture.

use std::path::PathBuf;

use persistence_kit::INSTALL_KEY_FILE;

use crate::estate_catalog::EstateBackend;
use crate::estate_catalog::EstateManifestEncryption;
use crate::estate_catalog::EstateRecord;
use crate::estate_catalog::EstateRecordKind;
use super::EstateOpenPosture;
use super::test_support::*;

/// Every row of the decision table, driven through `resolve_file`. Every row
/// runs before anything is reported, so one run names each row that disagrees
/// with the fixture.
#[test]
fn posture_table_matches_the_shared_fixture() {
    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../Tests/Conformance/estate_open_posture_fixture.json");
    let text = std::fs::read_to_string(&path).unwrap_or_else(|e| panic!("read {}: {e}", path.display()));
    let fixture: serde_json::Value = serde_json::from_str(&text).expect("fixture is JSON");
    let rows = fixture["rows"].as_array().expect("rows");
    assert!(rows.len() >= 12, "the table has at least the twelve shipping rows");
    let harness_build = cfg!(feature = "harness-keyfile");
    let mut exercised = 0;
    let mut disagreements: Vec<String> = Vec::new();
    for row in rows {
        let id = row["id"].as_str().unwrap();
        if row["harness"].as_bool().unwrap() != harness_build {
            // A harness row runs only in a harness build; a shipping row
            // only in a shipping build (a present key file would take the
            // harness branch first).
            continue;
        }
        let dir = scratch(id);
        let db = dir.join("estate.sqlite");
        match row["file"].as_str().unwrap() {
            "absent" => {}
            // A zero-length file opens as a new estate, as if absent.
            "empty" => std::fs::write(&db, b"").unwrap(),
            "plaintext" => std::fs::write(&db, b"SQLite format 3\0 and a body").unwrap(),
            "ciphertext" => std::fs::write(&db, [0x9au8; 64]).unwrap(),
            // A zero-length file with a second hard link (R-55). Windows
            // std exposes no stable link count, so EstateEncryption does
            // not see the link there and neither does this check; the
            // rows run on unix only.
            "emptyLinked" => {
                if !cfg!(unix) { continue; }
                std::fs::write(&db, b"").unwrap();
                std::fs::hard_link(&db, dir.join("another-name.sqlite")).unwrap();
            }
            // The aside a failed swap leaves while no file is at the canonical name,
            // and the plaintext original under `<name>.pre-encryption` beside it (R-93).
            // The open refuses it before any key call, so the key rows refuse too.
            "orphaned" => std::fs::write(dir.join("estate.sqlite.pre-encryption"), ORPHAN_ASIDE_BYTES).unwrap(),
            // The same aside beside a zero-length file at the canonical name (T13).
            // EstateEncryption's guard treats the empty name as missing, so the open
            // refuses it before any key call, exactly as it refuses `orphaned`.
            "emptyOrphaned" => {
                std::fs::write(&db, b"").unwrap();
                std::fs::write(dir.join("estate.sqlite.pre-encryption"), ORPHAN_ASIDE_BYTES).unwrap();
            }
            // `emptyLinked` beside the aside. The R-55 check runs before the orphan
            // check, so the refusal is `EstateFileHasOtherLinks`. Unix only, as
            // `emptyLinked` is: Windows std has no stable link count to classify it.
            "emptyLinkedOrphaned" => {
                if !cfg!(unix) { continue; }
                std::fs::write(&db, b"").unwrap();
                std::fs::hard_link(&db, dir.join("another-name.sqlite")).unwrap();
                std::fs::write(dir.join("estate.sqlite.pre-encryption"), ORPHAN_ASIDE_BYTES).unwrap();
            }
            other => panic!("{id}: unknown file state {other}"),
        }
        if row["key"].as_bool().unwrap() {
            std::fs::write(dir.join(INSTALL_KEY_FILE), [0x11u8; 32]).unwrap();
        }
        let registered = row["registered"].as_bool().unwrap();
        // An explicit manifest field is authoritative. Older rows encode only
        // a plaintext declaration, with false meaning no manifest, not encrypted.
        let manifest = match row.get("manifest").and_then(|v| v.as_str()) {
            Some("absent") => None,
            Some(word) => Some(manifest_encryption_named(word)),
            None if row["declaresPlaintext"].as_bool().unwrap() => Some(EstateManifestEncryption::Plaintext),
            None => None,
        };
        if let Some(encryption) = manifest {
            let kind = if registered { EstateRecordKind::Registered } else { EstateRecordKind::Transient };
            let record = EstateRecord::with("fixture-estate", &dir, kind, EstateBackend::Sqlite);
            assert_eq!(write_estate_manifest(&record, encryption), manifest, "row {id}: the catalog reads its declaration");
        }
        let backup = scratch_backup(&dir);
        let result = EstateOpenPosture::resolve_file(&db, registered, manifest, Some(&backup));
        let expected = row["expected"].as_str().unwrap();
        let got = outcome_name(&result);
        if got != expected {
            disagreements.push(format!("row {id}: expected {expected}, got {got}"));
        }
        if let Ok(posture) = &result {
            let pending = row.get("encryptionPending").and_then(|v| v.as_bool()).unwrap_or(false);
            if posture.encryption_pending != pending {
                disagreements.push(format!("row {id}: encryption pending is {}, expected {pending}", posture.encryption_pending));
            }
        }
        exercised += 1;
    }
    assert!(exercised >= 6, "the build exercised its half of the table ({exercised} rows)");
    assert!(disagreements.is_empty(), "{} row(s) disagree with the shared fixture:\n{}",
            disagreements.len(), disagreements.join("\n"));
}
