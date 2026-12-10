//! CognitionKit's public error types:
//!   - `RecipeError`: recipe guard failures
//!   - `SubstrateError` / `RecipeRunError`: substrate operation failures
//!   - `AnchorNotInRecalledSetError`: the anchor drawer is absent from the recalled set
//!
//! The behavioural meaning of each case is in COGNITIONKIT_SPEC § 6. This module
//! is the shipped shape. `Display` strings are kept stable so callers see the
//! same message across versions.

mod anchor_not_in_recalled_set_error;
mod anchor_not_in_recalled_set_error_display;
mod anchor_not_in_recalled_set_error_error;
mod max_migration_origin_entries;
mod max_migration_plans;
mod recipe_error;
mod recipe_error_display;
mod recipe_error_error;
mod recipe_run_error;
mod recipe_run_error_display;
mod recipe_run_error_error;
mod recipe_run_error_from_recipe_error;
mod recipe_run_error_from_substrate_error;
mod substrate_error;
mod substrate_error_display;
mod substrate_error_error;

pub use anchor_not_in_recalled_set_error::AnchorNotInRecalledSetError;
pub use max_migration_origin_entries::MAX_MIGRATION_ORIGIN_ENTRIES;
pub use max_migration_plans::MAX_MIGRATION_PLANS;
pub use recipe_error::RecipeError;
pub use recipe_run_error::RecipeRunError;
pub use substrate_error::SubstrateError;

#[cfg(test)]
mod tests;
