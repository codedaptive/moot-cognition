// Tests of the reported key origin (R1 to R8).
// Over 150 lines: the tests of the reported key origin; the conversion splits a test file only past 300 lines.

use persistence_kit::BackendConfiguration;
use persistence_kit::EstateConfiguration;
use persistence_kit::INSTALL_KEY_FILE;
use persistence_kit::SqliteStorage;
use persistence_kit::Storage;
use persistence_kit::create_install_key;
use persistence_kit::estate_migration::EstateFileState;
use persistence_kit::estate_migration::detect_estate_file_state;

use crate::estate_catalog::EstateManifestEncryption;
use super::EstateOpenPosture;
use super::EstateOpenPostureKeyOrigin;
use super::EstateOpenPostureKind;
use super::test_support::*;

/// R1 (install-key custody, round 2): a new registered estate with nothing
/// at the key path and no backup record mints its first key. The origin is
/// `Minted` beside `NewEncrypted`, and the key file exists afterwards.
#[test]
fn r1_new_registered_estate_with_nothing_at_the_key_path_reports_minted() {
    let dir = scratch("r1-minted");
    let db = dir.join("estate.sqlite");
    let backup = scratch_backup(&dir);
    let (posture, origin) = EstateOpenPosture::resolve_file_with_key_origin(&db, true, None, Some(&backup))
        .expect("a new registered estate opens");
    assert_eq!((posture.kind, origin), (EstateOpenPostureKind::NewEncrypted, Some(EstateOpenPostureKeyOrigin::Minted)));
    assert!(dir.join(INSTALL_KEY_FILE).is_file(), "the first key is created beside the database");
}

/// R2: a new registered estate whose key was already created beside it uses
/// that key. The origin is `Existing`: custody was found at the key path,
/// so nothing was minted and nothing was restored.
#[test]
fn r2_new_registered_estate_with_a_key_already_held_reports_existing() {
    let dir = scratch("r2-existing-key");
    let db = dir.join("estate.sqlite");
    let backup = scratch_backup(&dir);
    let key = create_install_key(&dir, &backup).unwrap();
    let (posture, origin) = EstateOpenPosture::resolve_file_with_key_origin(&db, true, None, Some(&backup))
        .expect("a new registered estate with its key opens");
    assert_eq!((posture.kind, origin), (EstateOpenPostureKind::NewEncrypted, Some(EstateOpenPostureKeyOrigin::Existing)));
    assert_eq!(std::fs::read(dir.join(INSTALL_KEY_FILE)).unwrap(), key, "the held key is used, not replaced");
}

/// R3: a new registered estate whose key file was deleted, with its backup
/// record intact, gets the backed-up key back. The origin is
/// `RecreatedFromBackup` (K-6), not `Minted`.
#[test]
fn r3_new_registered_estate_with_its_key_file_deleted_reports_recreated_from_backup() {
    let dir = scratch("r3-recreated");
    let db = dir.join("estate.sqlite");
    let backup = scratch_backup(&dir);
    let original = create_install_key(&dir, &backup).unwrap();
    std::fs::remove_file(dir.join(INSTALL_KEY_FILE)).unwrap();
    let (posture, origin) = EstateOpenPosture::resolve_file_with_key_origin(&db, true, None, Some(&backup))
        .expect("a new registered estate with a backed-up key opens");
    assert_eq!((posture.kind, origin), (EstateOpenPostureKind::NewEncrypted, Some(EstateOpenPostureKeyOrigin::RecreatedFromBackup)));
    assert_eq!(std::fs::read(dir.join(INSTALL_KEY_FILE)).unwrap(), original, "the key file is recreated from the backup, not minted");
}

/// R4: an existing ciphertext estate with its key file intact reports
/// `Existing`. The estate is created keyed through `SqliteStorage`, as the
/// keyed-open test does, so the file is a real encrypted database.
#[test]
fn r4_existing_ciphertext_estate_with_its_key_intact_reports_existing() {
    let dir = scratch("r4-existing-keyed");
    let db = dir.join("estate.sqlite");
    let backup = scratch_backup(&dir);
    assert_eq!(EstateOpenPosture::resolve_file(&db, true, None, Some(&backup)).unwrap().kind,
               EstateOpenPostureKind::NewEncrypted);
    let config = EstateConfiguration::new(uuid::Uuid::new_v4(), BackendConfiguration::Sqlite {
        path: db.to_string_lossy().into_owned(), busy_timeout_secs: 5.0,
    }).with_install_key_backup(backup.clone());
    let storage = SqliteStorage::new(config).expect("keyed open");
    storage.close().unwrap();
    drop(storage);
    assert_eq!(detect_estate_file_state(&db), EstateFileState::Ciphertext, "premise: the estate was created encrypted");
    let key = std::fs::read(dir.join(INSTALL_KEY_FILE)).unwrap();
    let (posture, origin) = EstateOpenPosture::resolve_file_with_key_origin(&db, true, None, Some(&backup))
        .expect("the keyed estate reopens");
    assert_eq!((posture.kind, origin), (EstateOpenPostureKind::ExistingEncrypted, Some(EstateOpenPostureKeyOrigin::Existing)));
    assert_eq!(std::fs::read(dir.join(INSTALL_KEY_FILE)).unwrap(), key, "the key file is left as it was");
}

/// R5: an existing ciphertext estate whose key file was deleted, with its
/// backup record intact, gets the key recreated from the backup (K-6). The
/// origin is `RecreatedFromBackup`. The key is created before the encrypted
/// file exists, because no first key may be minted beside a ciphertext
/// estate (R-78).
#[test]
fn r5_existing_ciphertext_estate_with_its_key_file_deleted_reports_recreated_from_backup() {
    let dir = scratch("r5-ciphertext-recreated");
    let db = dir.join("estate.sqlite");
    let backup = scratch_backup(&dir);
    let original = create_install_key(&dir, &backup).unwrap();
    std::fs::write(&db, [0x9au8; 64]).unwrap();
    std::fs::remove_file(dir.join(INSTALL_KEY_FILE)).unwrap();
    let (posture, origin) = EstateOpenPosture::resolve_file_with_key_origin(&db, true, None, Some(&backup))
        .expect("the ciphertext estate opens with its backed-up key");
    assert_eq!((posture.kind, origin), (EstateOpenPostureKind::ExistingEncrypted, Some(EstateOpenPostureKeyOrigin::RecreatedFromBackup)));
    assert_eq!(std::fs::read(dir.join(INSTALL_KEY_FILE)).unwrap(), original, "the key file is recreated from the backup");
}

/// R6: an existing ciphertext estate whose key file is present but unusable
/// (wrong length), with its backup record intact, takes the key from the
/// backup. The origin is `RestoredFromBackup`, and the unusable file is left
/// exactly as found (K-2, K-6). A harness build takes anything at the key
/// path as custody without loading it, so there the origin is `Existing`.
#[test]
fn r6_existing_ciphertext_estate_with_a_damaged_key_file_reports_restored_from_backup() {
    let dir = scratch("r6-ciphertext-restored");
    let db = dir.join("estate.sqlite");
    let backup = scratch_backup(&dir);
    create_install_key(&dir, &backup).unwrap();
    std::fs::write(&db, [0x9au8; 64]).unwrap();
    std::fs::write(dir.join(INSTALL_KEY_FILE), [0x11u8; 5]).unwrap();
    let (posture, origin) = EstateOpenPosture::resolve_file_with_key_origin(&db, true, None, Some(&backup))
        .expect("the ciphertext estate opens with its key restored from the backup");
    let expected = if cfg!(feature = "harness-keyfile") {
        EstateOpenPostureKeyOrigin::Existing
    } else {
        EstateOpenPostureKeyOrigin::RestoredFromBackup
    };
    assert_eq!((posture.kind, origin), (EstateOpenPostureKind::ExistingEncrypted, Some(expected)));
    assert_eq!(std::fs::read(dir.join(INSTALL_KEY_FILE)).unwrap(), vec![0x11u8; 5],
               "the unusable key file is left exactly as found");
}

/// R7: a declared-plaintext new estate is created plaintext and mints no
/// key, so its origin is `None`. A plaintext file opens plaintext with no
/// key loaded, so its origin is also `None`.
#[test]
fn r7_plaintext_postures_report_no_key_origin() {
    let declared_dir = scratch("r7-declared-plaintext");
    let declared_db = declared_dir.join("estate.sqlite");
    let declared_backup = scratch_backup(&declared_dir);
    let (declared, origin) = EstateOpenPosture::resolve_file_with_key_origin(&declared_db, true, Some(EstateManifestEncryption::Plaintext), Some(&declared_backup))
        .expect("a declared-plaintext new estate opens");
    assert_eq!((declared.kind, origin), (EstateOpenPostureKind::NewPlaintextDeclared, None));
    assert!(!declared_dir.join(INSTALL_KEY_FILE).exists(), "no key is minted for a plaintext estate");

    let file_dir = scratch("r7-plaintext-file");
    let file_db = file_dir.join("estate.sqlite");
    std::fs::write(&file_db, b"SQLite format 3\0 and a body").unwrap();
    let file_backup = scratch_backup(&file_dir);
    let (existing, origin) = EstateOpenPosture::resolve_file_with_key_origin(&file_db, true, None, Some(&file_backup))
        .expect("a plaintext file opens");
    assert_eq!((existing.kind, origin), (EstateOpenPostureKind::ExistingPlaintext, None));
}

/// R8: the old `resolve_file` returns the same posture as the new form's
/// first element for the R1 inputs. The two calls run in separate fresh
/// directories, since each mints its own first key.
#[test]
fn r8_old_resolve_file_returns_the_new_forms_posture() {
    let old_dir = scratch("r8-old-form");
    let new_dir = scratch("r8-new-form");
    let old = EstateOpenPosture::resolve_file(&old_dir.join("estate.sqlite"), true, None, Some(&scratch_backup(&old_dir)))
        .expect("the old form opens a new registered estate");
    let (new, origin) = EstateOpenPosture::resolve_file_with_key_origin(&new_dir.join("estate.sqlite"), true, None, Some(&scratch_backup(&new_dir)))
        .expect("the new form opens a new registered estate");
    assert_eq!(old, new, "the posture is the same in both forms");
    assert_eq!(origin, Some(EstateOpenPostureKeyOrigin::Minted));
}
