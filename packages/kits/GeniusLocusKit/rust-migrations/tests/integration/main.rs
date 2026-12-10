// The integration group of genius-locus-kit-migrations: tests that run a real
// coordinator's duty over a migrated estate. Selected only by GROUP=integration.
#[cfg(feature = "migration-v1-7-to-v1-8")]
#[path = "../../../rust/tests/integration/fact_extraction_off_support.rs"]
mod fact_extraction_off_support;
#[cfg(feature = "migration-v1-7-to-v1-8")]
mod migrated_estate_fact_extraction_tests;
