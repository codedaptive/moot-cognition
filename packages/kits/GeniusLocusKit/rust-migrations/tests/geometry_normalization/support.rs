// Shared setup for the geometry normalization tests: the header reserve reader, the
// injected-reserve fixture and per-test scratch paths.

use persistence_kit::encryption::sqlite_open_v2;
use rusqlite::OpenFlags;
use rusqlite::ffi as sqlite_ffi;
use std::ffi::c_void;
use std::fs;
use std::path::PathBuf;

// Per-test scratch directories removed on drop, pass or panic.
use crate::scratch;

// MARK: - File-header reserve reader (no SQLite connection)

/// Read byte 20 from the SQLite 3 file header: "Reserved space per page."
/// Returns None when the file is absent or shorter than 100 bytes.
pub(super) fn read_reserve_bytes(path: &PathBuf) -> Option<u8> {
    let data = fs::read(path).ok()?;
    if data.len() < 100 {
        return None;
    }
    // SQLite file format 3 specification §1.3.8: offset 20 = reserved bytes per page.
    // Apple's SEE sqlite3 sets this to 12 (per-page IV). Our estate files set this to 0.
    Some(data[20])
}

// MARK: - Raw-SQLite injected-reserve fixture builder

/// Create a plaintext SQLite file with per-page reserved bytes set to 12 BEFORE the
/// first page write. The rusqlite `file_control` API calls sqlite3_file_control with
/// opcode SQLITE_FCNTL_RESERVE_BYTES (38). After setting the reserve, write `row_count`
/// rows to `fixture_rows` and checkpoint so the header propagates to the main file.
pub(super) fn make_raw_reserve_estate(path: &PathBuf, row_count: usize) -> rusqlite::Result<()> {
    let conn = sqlite_open_v2(
        path,
        OpenFlags::SQLITE_OPEN_READ_WRITE | OpenFlags::SQLITE_OPEN_CREATE,
    )
    .expect("SQLite initialisation refused")?;
    // SQLITE_FCNTL_RESERVE_BYTES (opcode 38, sqlite3.h): set per-page reserved bytes
    // before the first write so the header (byte 20) records reserve=12. This is the
    // same opcode Apple's SEE sqlite3 uses implicitly when it reserves 12 bytes per
    // page for per-page IVs. Must be called before the first page write.
    let mut reserve_bytes: i32 = 12;
    let rc = unsafe {
        sqlite_ffi::sqlite3_file_control(
            conn.handle(),
            std::ptr::null(), // NULL = main database ("main")
            38,               // SQLITE_FCNTL_RESERVE_BYTES
            &mut reserve_bytes as *mut i32 as *mut c_void,
        )
    };
    if rc != sqlite_ffi::SQLITE_OK {
        return Err(rusqlite::Error::SqliteFailure(
            rusqlite::ffi::Error::new(rc),
            Some(format!("SQLITE_FCNTL_RESERVE_BYTES rc={rc}")),
        ));
    }
    conn.execute_batch("PRAGMA journal_mode = WAL;")?;
    conn.execute_batch(
        "CREATE TABLE fixture_rows (id INTEGER PRIMARY KEY, value TEXT NOT NULL);",
    )?;
    for i in 0..row_count {
        conn.execute(
            "INSERT INTO fixture_rows (value) VALUES (?1)",
            [format!("row{}", i)],
        )?;
    }
    // Checkpoint: propagates WAL pages (including the reserve=12 header) to main file.
    conn.execute_batch("PRAGMA wal_checkpoint(TRUNCATE);")?;
    Ok(())
}

/// A database path in its own scratch directory. The directory, with the file's
/// sidecars and any `db.key` placed beside it, is removed on pass and on panic.
/// Each caller gets its own directory, so no two tests share a `db.key`.
pub(super) fn scratch_path(label: &str) -> (scratch::ScratchDir, PathBuf) {
    let dir = scratch::ScratchDir::new(&format!("geo-{label}"));
    let path = dir.join("estate.sqlite3");
    (dir, path)
}
