//! The estate settings in the preferences table (`estate_preference_table.rs`,
//! `EstateSettingKeys`) and the upgrade's manifest fold
//! (`manifest_preference_fold.rs`):
//!
//! - table: each setting key reads back what was written, the keyed families
//!   read by prefix, an overwrite replaces the value, an estate without the
//!   table reads every setting unset; a key outside the declared set (a Jev
//!   row, a closed row, a calibration key, a bare prefix) is refused with
//!   nothing written.
//! - readers: every moved preference reads and writes through the table: the
//!   switch, the fact confidence floor, the modes config and the two
//!   preferred-worker families land as table rows, the manifest holds none of
//!   them, and a manifest row alone is not read (no fallback).
//! - fold: on a SQLite fixture estate whose manifest holds every moved kind,
//!   the fold copies each value exactly, keeps a value the table already
//!   holds, removes the moved manifest rows and leaves the others; a second
//!   run finds nothing and writes nothing.
//! - guards: the reads are guarded as the writes are; the key guard gives the
//!   shared vector's verdict (Swift `estateSettingKeyVector`); the manifest-row
//!   removal refuses identity keys.
//! - failures: a failed table write leaves the manifest unchanged; a failed
//!   manifest removal leaves every value in the table and the rerun finishes;
//!   a table row whose value does not read as text is kept.
//!
//! Each bullet's tests live in the piece of the same name (`table`,
//! `readers`, `fold`, `guards`, `failures`); shared setup is in `support`.
//!
//! Swift twin: EstateSettingTests.swift.

mod failures;
mod fold;
mod guards;
mod readers;
mod support;
mod table;
