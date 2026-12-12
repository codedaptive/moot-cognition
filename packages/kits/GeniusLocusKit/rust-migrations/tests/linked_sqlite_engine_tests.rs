use rusqlite::Connection;

use crate::vendored_define::vendored_define;

extern crate sqlcipher;

fn open_linked_engine() -> Connection {
    persistence_kit::encryption::sqlite_open_v2(":memory:", rusqlite::OpenFlags::default())
        .expect("SQLite initialisation refused")
        .expect("open the in-memory connection on the linked engine")
}

#[test]
fn linked_sqlite_version_number_is_the_vendored_one() {
    let _engine = open_linked_engine();
    let declared = vendored_define("include/sqlite3.h", "SQLITE_VERSION_NUMBER");
    let expected: i32 = declared.parse().unwrap_or_else(|error| {
        panic!("SQLITE_VERSION_NUMBER in include/sqlite3.h is {declared:?}, not an integer: {error}")
    });
    assert_eq!(
        rusqlite::version_number(),
        expected,
        "the linked SQLite is {}, the vendored sqlite3.h declares {expected}: a bundled* rusqlite \
         feature in the crate graph links libsqlite3-sys's own engine",
        rusqlite::version_number()
    );
}

#[test]
fn linked_sqlcipher_cipher_version_is_the_vendored_one() {
    let conn = open_linked_engine();
    let expected = vendored_define("sqlite3.c", "CIPHER_VERSION_NUMBER");
    let cipher_version: Option<String> = conn
        .query_row("PRAGMA cipher_version", [], |row| row.get(0))
        .expect("PRAGMA cipher_version must return a row: the linked engine is not SQLCipher");
    let cipher_version = cipher_version.expect("PRAGMA cipher_version returned NULL");
    assert!(
        cipher_version.starts_with(&expected),
        "the linked SQLCipher reports {cipher_version:?}, the vendored sqlite3.c declares \
         {expected:?}: a bundled* rusqlite feature in the crate graph links libsqlite3-sys's own \
         SQLCipher"
    );
}
