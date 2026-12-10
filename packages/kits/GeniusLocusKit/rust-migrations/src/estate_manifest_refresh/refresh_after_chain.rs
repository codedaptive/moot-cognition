// Rewrites `estate.json` after the migration chain ran.

use genius_locus_kit::estate_catalog::{EstateCatalogError, EstateManifestEncryption, EstateRecord};
use genius_locus_kit::estate_format::EstateFormatVersion;

use super::refresh;

/// Rewrite `estate.json` after the migration chain ran. Returns whether the
/// file changed. `now_millis` is the wall clock at the command boundary.
///
/// The format recorded is `EstateFormatVersion::CURRENT` because that is the
/// postcondition of every `Ok` from `run_migration_chain`: an unstamped
/// estate is refused (`MigrationRequired`, never an `Ok`), a current estate returns at once,
/// and the last capsule of a compiled chain writes the CURRENT stamp before
/// the chain returns (`migration_chain_tests::a_chain_that_returns_ok_leaves_the_estate_current`
/// pins it).
pub fn refresh_after_chain(
    estate: &EstateRecord,
    encryption: EstateManifestEncryption,
    now_millis: i64,
) -> Result<bool, EstateCatalogError> {
    refresh(estate, EstateFormatVersion::CURRENT, encryption, now_millis)
}
