//! A test-local `Storage` decorator that applies S-197's rule in this zone: a
//! row operation (read or write, through the storage's row store or a
//! transaction's) on a table that no `open`, `migrate` or `open_existing` on
//! THIS instance has declared is refused before it reaches the backend. The
//! SQLite backend under it still reads an undeclared table by storage class,
//! so without the decorator a test cannot tell a declared read from an
//! undeclared one. A gate wraps a NEW storage instance over an estate file an
//! earlier instance wrote, because declarations are per instance (S-205 item
//! 5). The decorator is test-only (S-220): production code has no seam for it.
//! The kit's test program and the migrations crate's test program both
//! compile this file. Swift twin: `UndeclaredTableRefusingStorage` in
//! Tests/GeniusLocusKitTests/UndeclaredTableRefusingStorage.swift.
//!
//! Each program uses part of the ledger's surface, so the unused part would
//! warn in the other.
#![allow(dead_code)]

use std::collections::{BTreeMap, BTreeSet};
use std::sync::{Arc, Mutex};

use persistence_kit::dataset_store::DatasetStore;
use persistence_kit::maintenance::{MaintenanceError, MaintenanceProgress, MaintenanceReport};
use persistence_kit::schema::SchemaDeclaration;
use persistence_kit::*;

/// The tables declared on one decorated instance, and the refusals it made.
#[derive(Default)]
pub struct DeclaredTableLedger {
    declared: Mutex<BTreeSet<String>>,
    refused: Mutex<Vec<String>>,
}

impl DeclaredTableLedger {
    fn declare(&self, schema: &SchemaDeclaration) {
        let mut declared = self.declared.lock().unwrap();
        for table in &schema.tables { declared.insert(table.name.clone()); }
    }

    fn check(&self, table: &str) -> StorageResult<()> {
        if self.declared.lock().unwrap().contains(table) { return Ok(()); }
        self.refused.lock().unwrap().push(table.to_string());
        Err(StorageError::InvalidQuery { detail: format!("undeclared table: {table}") })
    }

    /// Every table a row operation was refused on, in order.
    pub fn refused(&self) -> Vec<String> { self.refused.lock().unwrap().clone() }

    /// Whether `table` is declared on the instance.
    pub fn is_declared(&self, table: &str) -> bool { self.declared.lock().unwrap().contains(table) }
}

/// A forwarding row store that refuses every operation on an undeclared table.
struct RefusingRowStore { inner: Arc<dyn RowStore>, ledger: Arc<DeclaredTableLedger> }

impl RowStore for RefusingRowStore {
    fn insert(&self, table: &str, values: BTreeMap<String, TypedValue>) -> StorageResult<RowHandle> {
        self.ledger.check(table)?;
        self.inner.insert(table, values)
    }
    fn upsert(&self, table: &str, values: BTreeMap<String, TypedValue>, conflict_columns: &[String]) -> StorageResult<RowHandle> {
        self.ledger.check(table)?;
        self.inner.upsert(table, values, conflict_columns)
    }
    fn update(&self, table: &str, values: BTreeMap<String, TypedValue>, predicate: &StoragePredicate) -> StorageResult<usize> {
        self.ledger.check(table)?;
        self.inner.update(table, values, predicate)
    }
    fn delete(&self, table: &str, predicate: &StoragePredicate) -> StorageResult<usize> {
        self.ledger.check(table)?;
        self.inner.delete(table, predicate)
    }
    fn insert_sync(&self, table: &str, values: BTreeMap<String, TypedValue>) -> StorageResult<RowHandle> {
        self.ledger.check(table)?;
        self.inner.insert_sync(table, values)
    }
    fn upsert_sync(&self, table: &str, values: BTreeMap<String, TypedValue>, conflict_columns: &[String]) -> StorageResult<RowHandle> {
        self.ledger.check(table)?;
        self.inner.upsert_sync(table, values, conflict_columns)
    }
    fn delete_sync(&self, table: &str, predicate: &StoragePredicate) -> StorageResult<usize> {
        self.ledger.check(table)?;
        self.inner.delete_sync(table, predicate)
    }
    fn query(&self, table: &str, predicate: Option<&StoragePredicate>, order_by: &[OrderClause],
             limit: Option<usize>, offset: Option<usize>) -> StorageResult<Vec<StorageRow>> {
        self.ledger.check(table)?;
        self.inner.query(table, predicate, order_by, limit, offset)
    }
    fn query_projected(&self, table: &str, columns: &[&str], predicate: Option<&StoragePredicate>,
                       order_by: &[OrderClause], limit: Option<usize>, offset: Option<usize>) -> StorageResult<Vec<StorageRow>> {
        self.ledger.check(table)?;
        self.inner.query_projected(table, columns, predicate, order_by, limit, offset)
    }
    fn count(&self, table: &str, predicate: Option<&StoragePredicate>) -> StorageResult<usize> {
        self.ledger.check(table)?;
        self.inner.count(table, predicate)
    }
    fn query_projected_skip_corrupt(&self, table: &str, columns: &[&str], predicate: Option<&StoragePredicate>,
                                    order_by: &[OrderClause], limit: Option<usize>, offset: Option<usize>)
        -> StorageResult<(Vec<StorageRow>, usize)> {
        self.ledger.check(table)?;
        self.inner.query_projected_skip_corrupt(table, columns, predicate, order_by, limit, offset)
    }
    fn query_skip_corrupt(&self, table: &str, predicate: Option<&StoragePredicate>, order_by: &[OrderClause],
                          limit: Option<usize>, offset: Option<usize>) -> StorageResult<(Vec<StorageRow>, usize)> {
        self.ledger.check(table)?;
        self.inner.query_skip_corrupt(table, predicate, order_by, limit, offset)
    }
}

/// A transaction whose row store refuses undeclared tables.
struct RefusingTransaction<'a> { base: &'a dyn StorageTransaction, ledger: Arc<DeclaredTableLedger> }

impl StorageTransaction for RefusingTransaction<'_> {
    fn row_store(&self) -> Arc<dyn RowStore> {
        Arc::new(RefusingRowStore { inner: self.base.row_store(), ledger: Arc::clone(&self.ledger) })
    }
    fn blob_store(&self) -> Arc<dyn BlobStore> { self.base.blob_store() }
    fn audit_log(&self) -> Arc<dyn AuditLog> { self.base.audit_log() }
}

/// A forwarding `Storage` that declares a table only when `open`, `migrate` or
/// `open_existing` succeeds on this instance, and refuses row operations on any
/// other table. Every other member forwards unchanged.
pub struct UndeclaredTableRefusingStorage { inner: Arc<dyn Storage>, pub ledger: Arc<DeclaredTableLedger> }

impl UndeclaredTableRefusingStorage {
    /// Wrap `inner`, an instance on which nothing has been declared yet.
    pub fn wrap(inner: Arc<dyn Storage>) -> Arc<Self> {
        Arc::new(Self { inner, ledger: Arc::new(DeclaredTableLedger::default()) })
    }
}

impl Storage for UndeclaredTableRefusingStorage {
    fn configuration(&self) -> &EstateConfiguration { self.inner.configuration() }
    fn row_store(&self) -> Arc<dyn RowStore> {
        Arc::new(RefusingRowStore { inner: self.inner.row_store(), ledger: Arc::clone(&self.ledger) })
    }
    fn blob_store(&self) -> Arc<dyn BlobStore> { self.inner.blob_store() }
    fn audit_log(&self) -> Arc<dyn AuditLog> { self.inner.audit_log() }
    fn observer(&self) -> Arc<dyn StorageObserver> { self.inner.observer() }
    fn capture_inventory_snapshot(&self, limits: InventorySnapshotLimits) -> InventorySnapshotResult<InventorySnapshot> {
        self.inner.capture_inventory_snapshot(limits)
    }
    fn dataset_store(&self) -> StorageResult<Arc<dyn DatasetStore>> { self.inner.dataset_store() }
    fn merge_shard(&self, shard_path: &str, copy_sql: &[String]) -> StorageResult<()> { self.inner.merge_shard(shard_path, copy_sql) }
    fn encryption_pending(&self) -> bool { self.inner.encryption_pending() }
    fn open(&self, schema: &SchemaDeclaration) -> StorageResult<()> {
        self.inner.open(schema)?;
        self.ledger.declare(schema);
        Ok(())
    }
    fn close(&self) -> StorageResult<()> { self.inner.close() }
    fn current_schema_version(&self) -> StorageResult<i32> { self.inner.current_schema_version() }
    fn current_schema_version_for(&self, kit_id: &str) -> StorageResult<i32> { self.inner.current_schema_version_for(kit_id) }
    fn table_exists(&self, name: &str) -> StorageResult<bool> { self.inner.table_exists(name) }
    fn has_no_tables(&self) -> StorageResult<bool> { self.inner.has_no_tables() }
    fn schema_ledger_version_for(&self, kit_id: &str) -> StorageResult<persistence_kit::SchemaLedgerVersion> {
        self.inner.schema_ledger_version_for(kit_id)
    }
    fn open_existing(&self, schema: &SchemaDeclaration) -> StorageResult<()> {
        self.inner.open_existing(schema)?;
        self.ledger.declare(schema);
        Ok(())
    }
    fn rename_schema_kit(&self, old: &str, new: &str) -> StorageResult<SchemaKitRenameOutcome> { self.inner.rename_schema_kit(old, new) }
    fn migrate(&self, schema: &SchemaDeclaration) -> StorageResult<()> {
        self.inner.migrate(schema)?;
        self.ledger.declare(schema);
        Ok(())
    }
    fn transaction(&self, isolation: IsolationLevel,
                   block: &mut dyn FnMut(&dyn StorageTransaction) -> StorageResult<()>) -> StorageResult<()> {
        let ledger = Arc::clone(&self.ledger);
        self.inner.transaction(isolation, &mut |transaction| {
            block(&RefusingTransaction { base: transaction, ledger: Arc::clone(&ledger) })
        })
    }
    fn with_bulk_writes(&self, block: &mut dyn FnMut() -> StorageResult<()>) -> StorageResult<()> { self.inner.with_bulk_writes(block) }
    fn with_deferred_checkpoints(&self, wal_pages: i64, block: &mut dyn FnMut() -> StorageResult<()>) -> StorageResult<()> {
        self.inner.with_deferred_checkpoints(wal_pages, block)
    }
    fn estimated_reclaimable_bytes(&self) -> Result<i64, MaintenanceError> { self.inner.estimated_reclaimable_bytes() }
    fn perform_maintenance(
        &self,
        progress: Option<&(dyn Fn(MaintenanceProgress) + Send + Sync)>,
        should_cancel: Option<&(dyn Fn() -> bool + Send + Sync)>,
    ) -> Result<MaintenanceReport, MaintenanceError> {
        self.inner.perform_maintenance(progress, should_cancel)
    }
}
