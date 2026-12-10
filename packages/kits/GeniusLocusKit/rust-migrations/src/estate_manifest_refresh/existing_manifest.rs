// The manifest on disk, shared by the refresh and the plaintext check.

use genius_locus_kit::estate_catalog::{EstateCatalog, EstateCatalogError, EstateManifest, EstateRecord};

/// The manifest on disk, `None` when there is none, or the catalog's refusal
/// when one is present and unreadable. "No manifest" and "refused manifest"
/// are the two cases the refresh must tell apart.
pub(super) fn existing_manifest(estate: &EstateRecord) -> Result<Option<EstateManifest>, EstateCatalogError> {
    if !estate.manifest_path().exists() {
        return Ok(None);
    }
    EstateCatalog::read_manifest(estate).map(Some)
}
