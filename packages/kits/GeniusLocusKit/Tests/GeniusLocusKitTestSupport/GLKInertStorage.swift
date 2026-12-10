import Foundation
import PersistenceKit
import SubstrateTypes

/// A fail-closed storage double for tests that only need an open handle.
public struct GLKInertStorage: Storage {
    public let configuration: EstateConfiguration
    public init(estateID: UUID) {
        configuration = EstateConfiguration(estateID: estateID, backend: .inMemory)
    }
    public var rowStore: any RowStore { InertRows() }
    public var blobStore: any BlobStore { InertBlobs() }
    public var auditLog: any AuditLog { InertAudit() }
    public var observer: any StorageObserver { InertObserver() }
    public func open(schema: SchemaDeclaration) async throws { throw inertError }
    public func close() async {}
    public func transaction<T: Sendable>(isolation: IsolationLevel, _ block: @Sendable (any StorageTransaction) async throws -> T) async throws -> T { throw inertError }
    public func withBulkWrites<T: Sendable>(_ body: @Sendable () async throws -> T) async throws -> T { throw inertError }
    public func withDeferredCheckpoints<T: Sendable>(walPages: Int, _ body: @Sendable () async throws -> T) async throws -> T { throw inertError }
    public func currentSchemaVersion() async throws -> Int { throw inertError }
    public func currentSchemaVersion(for kitID: String) async throws -> Int { throw inertError }
    public func renameSchemaKit(from oldKitID: String, to newKitID: String) async throws -> SchemaKitRenameOutcome { throw inertError }
    public func migrate(to schema: SchemaDeclaration) async throws { throw inertError }
}

private var inertError: StorageError { .featureGated(feature: "inert test storage") }

private struct InertRows: RowStore {
    func insert(table: String, values: [String: TypedValue]) async throws -> RowHandle { throw inertError }
    func upsert(table: String, values: [String: TypedValue], conflictColumns: [String]) async throws -> RowHandle { throw inertError }
    func update(table: String, values: [String: TypedValue], where: StoragePredicate) async throws -> Int { throw inertError }
    func delete(table: String, where: StoragePredicate) async throws -> Int { throw inertError }
    func query(table: String, where predicate: StoragePredicate?, orderBy: [OrderClause], limit: Int?, offset: Int?) async throws -> [StorageRow] { throw inertError }
    func count(table: String, where predicate: StoragePredicate?) async throws -> Int { throw inertError }
}

private struct InertBlobs: BlobStore {
    func put(key: BlobKey, bytes: Data) async throws { throw inertError }
    func get(key: BlobKey) async throws -> Data? { throw inertError }
    func delete(key: BlobKey) async throws { throw inertError }
    func exists(key: BlobKey) async throws -> Bool { throw inertError }
    func size(key: BlobKey) async throws -> Int? { throw inertError }
    func listKeys() async throws -> [BlobKey] { throw inertError }
}

private struct InertAudit: AuditLog {
    func append(_ event: AuditEvent) async throws { throw inertError }
    func appendBatch(_ events: [AuditEvent]) async throws { throw inertError }
    func iterate(after: HLC?, rowID: UUID?, limit: Int) async throws -> [AuditEvent] { throw inertError }
    func eventsForRow(_ rowID: UUID) async throws -> [AuditEvent] { throw inertError }
    func count() async throws -> Int { throw inertError }
}

private struct InertObserver: StorageObserver {
    func observe(table: String, events: Set<StorageEvent>) -> AsyncStream<TableChange> { AsyncStream { $0.finish() } }
    func observeBlobs() -> AsyncStream<BlobChange> { AsyncStream { $0.finish() } }
}
