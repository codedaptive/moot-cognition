//! The fact-extraction duty through `EstateCoordinator`: batch outcomes,
//! superseded sources, recipe refresh, scheduling, shaped extraction,
//! execution identity, template bits and ASCII refusals at activation. Shared
//! setup is in `fact_extraction_duty_tests/support.rs`.

mod ascii_refusals;
mod batch_outcomes;
mod execution_identity;
mod recipe_refresh;
mod scheduling;
mod settle_clock;
mod shaped_extraction;
mod superseded_sources;
mod support;
mod template_bits;
