// Tests of the estate's own manifest beside a key, an earlier ciphertext or
// the mint scan's size limit.

use persistence_kit::INSTALL_KEY_FILE;
use persistence_kit::create_install_key;
use persistence_kit::estate_migration::EstateFileState;
use persistence_kit::estate_migration::detect_estate_file_state;

use crate::estate_catalog::EstateManifestEncryption;
use crate::estate_catalog::EstateRecord;
use super::EstateOpenPosture;
use super::EstateOpenPostureError;
use super::EstateOpenPostureKeyOrigin;
use super::EstateOpenPostureKind;
use super::refusal_test_support::*;
use super::test_support::*;

/// Item 3d: an encrypted manifest with the estate's key already beside it is
/// not refused. A key beside an encrypted manifest is the state a create leaves
/// once its key and manifest are written, before the estate file exists. The
/// key is adopted: the posture is `NewEncrypted` with origin `Existing`, and
/// the key file is left as it was.
#[test]
fn c3d_an_encrypted_manifest_with_its_key_beside_it_adopts_the_key() {
    let dir = scratch("c3d-manifest-key");
    let db = dir.join("estate.sqlite");
    let backup = scratch_backup(&dir);
    let key = create_install_key(&dir, &backup).unwrap();
    let record = EstateRecord::new("c3d-estate", &dir);
    let manifest = write_estate_manifest(&record, EstateManifestEncryption::Encrypted);
    assert_eq!(manifest, Some(EstateManifestEncryption::Encrypted), "premise: the manifest declares encryption");
    let (posture, origin) = EstateOpenPosture::resolve_file_with_key_origin(&db, true, manifest, Some(&backup))
        .expect("an encrypted manifest with its key beside it opens");
    assert_eq!((posture.kind, origin), (EstateOpenPostureKind::NewEncrypted, Some(EstateOpenPostureKeyOrigin::Existing)));
    assert_eq!(std::fs::read(dir.join(INSTALL_KEY_FILE)).unwrap(), key, "the held key is used, not replaced");
}

/// Item 3e, R-200: a plaintext manifest with a key beside it and no estate file
/// yet is a new plaintext estate. The declaration is honoured: the posture is
/// `NewPlaintextDeclared` with no key origin and nothing pending, no key is
/// loaded or minted, and the key file and its backup record are left as they were.
#[test]
fn c3e_a_plaintext_manifest_with_a_key_beside_it_stays_plaintext_and_keeps_the_key() {
    let dir = scratch("c3e-plaintext-manifest-key");
    let db = dir.join("estate.sqlite");
    let backup = scratch_backup(&dir);
    let key = create_install_key(&dir, &backup).unwrap();
    let record = EstateRecord::new("c3e-estate", &dir);
    let manifest = write_estate_manifest(&record, EstateManifestEncryption::Plaintext);
    assert_eq!(manifest, Some(EstateManifestEncryption::Plaintext), "premise: the manifest declares plaintext");
    let (posture, origin) = EstateOpenPosture::resolve_file_with_key_origin(&db, true, manifest, Some(&backup))
        .expect("a plaintext declaration with a key beside it opens");
    assert_eq!((posture.kind, origin), (EstateOpenPostureKind::NewPlaintextDeclared, None));
    assert!(!posture.encryption_pending, "a new plaintext estate has nothing pending");
    assert_eq!(std::fs::read(dir.join(INSTALL_KEY_FILE)).unwrap(), key, "the key file is left as it was");
    assert_eq!(backup_records(&dir), 1, "no backup record beyond the one create_install_key wrote");
}

#[test]
fn own_encrypted_manifest_refuses_absent_main_before_backup_ciphertext() {
    assert_own_manifest_refusal_with_earlier_ciphertext(false, "estate.bak.sqlite");
}

#[test]
fn own_encrypted_manifest_refuses_empty_main_before_backup_ciphertext() {
    assert_own_manifest_refusal_with_earlier_ciphertext(true, "estate.bak.sqlite");
}

#[test]
fn own_encrypted_manifest_refuses_absent_main_before_a_ciphertext() {
    assert_own_manifest_refusal_with_earlier_ciphertext(false, "a.sqlite");
}

#[test]
fn own_encrypted_manifest_refuses_empty_main_before_a_ciphertext() {
    assert_own_manifest_refusal_with_earlier_ciphertext(true, "a.sqlite");
}

/// A catalog-valid encrypted manifest is authoritative even when its size
/// exceeds the mint safety scan's limit. The open must not reach that scan.
#[test]
fn oversized_encrypted_manifest_refuses_without_reaching_the_mint_scan() {
    for empty_main in [false, true] {
        let dir = scratch(&format!("manifest-scan-boundary-{empty_main}"));
        let db = dir.join("estate.sqlite");
        let record = EstateRecord::new("own-estate", &dir);
        write_estate_manifest(&record, EstateManifestEncryption::Encrypted);
        if empty_main { std::fs::write(&db, b"").unwrap(); }
        let manifest = record.manifest_path();
        let mut manifest_bytes = std::fs::read(&manifest).unwrap();
        // Trailing JSON whitespace passes the catalog but exceeds the
        // shared mint safety scan's bounded-read limit of 65,536 bytes.
        manifest_bytes.extend(std::iter::repeat_n(b' ', 65_537));
        std::fs::write(&manifest, &manifest_bytes).unwrap();
        let declaration = EstateOpenPosture::manifest_encryption_of(&record).unwrap();
        assert_eq!(declaration, Some(EstateManifestEncryption::Encrypted), "premise: the catalog accepts this encrypted manifest");
        let backup = scratch_backup(&dir);
        let error = EstateOpenPosture::resolve_file_with_key_origin(&db, true, declaration, Some(&backup))
            .expect_err("the catalog-valid encrypted manifest refuses before the mint safety scan");
        assert!(matches!(&error, EstateOpenPostureError::EncryptedManifestWithoutKey { database, manifest: refused_manifest }
                if database == &db && refused_manifest == &manifest),
                "the catalog's encrypted declaration decides the refusal: {error:?}");
        assert_encrypted_manifest_refusal_text(&error.to_string(), &db, &manifest);
        assert_encrypted_manifest_refusal_wrote_nothing(&dir, &manifest, &manifest_bytes);
        assert!(!dir.join("key-backup").exists(), "no backup directory was created");
        assert_eq!(detect_estate_file_state(&db), if empty_main { EstateFileState::Empty } else { EstateFileState::Absent });
        if empty_main { assert!(std::fs::read(&db).unwrap().is_empty()); }
    }
}
