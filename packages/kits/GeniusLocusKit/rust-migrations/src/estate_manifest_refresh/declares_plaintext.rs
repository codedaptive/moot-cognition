// Whether an estate's manifest declares plaintext.

use genius_locus_kit::estate_catalog::{EstateManifestEncryption, EstateRecord};

use super::existing_manifest::existing_manifest;

/// Whether the estate's manifest declares plaintext. A missing manifest means
/// the encrypted default; a manifest the catalog refuses is not read as a
/// declaration either (the open path refuses it in `EstateOpenPosture`).
pub fn declares_plaintext(estate: &EstateRecord) -> bool {
    matches!(existing_manifest(estate), Ok(Some(m)) if m.encryption == EstateManifestEncryption::Plaintext)
}
