// geometry_normalization.rs
//
// Integration tests for the Rust geometry normalization capsule.
//
// Covers:
//   1. Injected-reserve fixture: SQLite file with per-page reserve=12 written via
//      rusqlite's file-control API before the first page write.
//   2. Normalization: run_geometry_normalization returns a report showing the estate
//      was normalized; file header byte 20 is 0 after the capsule runs.
//   3. Pass-through: reserve=0 estate produces no normalization work.
//   4. Idempotence: second call returns no-op outcome.
//   5. Row-count parity: all rows survive the copy into the sibling.
//   6. Key-backed skip, sibling-creation failure, and the canonical file's mode.
//
// The tests that must act while the sibling exists (its mode, and cleanup after
// a failed rename) are unit tests in src/geometry_normalization/run_geometry_normalization_tests.rs: they drive a
// #[cfg(test)] hook the normalizer fires at those points, which this program
// cannot see.


// Concurrency: these tests take no lock and run in parallel in this process. Each estate is
// built in its own ScratchDir, because the key-backed guard is directory-scoped: a db.key in a
// shared parent makes every estate in that directory skip normalization. Concurrent
// normalizations of distinct estates are independent, which concurrent_estates_normalize_independently
// proves.

mod concurrent;
mod key_backed_skip_and_mode;
mod normalization;
mod refusals;
mod support;
