import Foundation
import PersistenceKit

/// Holds the single stable format row and validates the current format. It
/// carries no migration state and no knowledge of legacy layouts.
public actor EstateFormatStore {
    public static let schemaDeclaration = SchemaDeclaration(
        kitID: "GLKEstateFormat",
        version: 1,
        tables: [
            TableDeclaration(
                name: "glk_estate_format",
                columns: [
                    .text("id", nullable: false),
                    .int("major", nullable: false),
                    .int("minor", nullable: false),
                    .timestamp("updated_at", nullable: false),
                ],
                primaryKey: ["id"]
            )
        ]
    )

    private static let singletonID = "estate-format"
    private let storage: any Storage

    public init(storage: any Storage) {
        self.storage = storage
    }

    /// The format table's declaration at the version the GLKEstateFormat ledger
    /// records. The read registers it with `openExisting` before the query, so the
    /// stamp read is declared on this storage instance (S-205 item 5, S-221 R3).
    /// At ledger 0 the declaration carries version 0, which is what lets
    /// `openExisting`'s ledger gate pass on a table the composite created without
    /// recording this kit; the table itself is still validated column by column.
    /// The layout is version 1's, the only one this kit has declared.
    private static func declaration(atLedger ledger: Int) -> SchemaDeclaration {
        SchemaDeclaration(kitID: schemaDeclaration.kitID, version: ledger, tables: schemaDeclaration.tables)
    }

    /// Read without creating the format table, and without any write. The
    /// format table's declaration is registered first (`openExisting`: no DDL,
    /// no ledger or audit row), at the version the ledger records, so the
    /// singleton is read and decoded by its declared types on every storage
    /// instance, a reopened one included. With zero schema registration, an
    /// absent or unreadable table, or a missing singleton row, means an unstamped
    /// estate (nil), which the core must refuse. A registered table whose
    /// declaration does not validate, whose query fails, or whose singleton row is
    /// missing throws `storage`: corruption or backend failure, not an unstamped
    /// estate. A readable singleton row decodes whether or not the table is
    /// registered (SPEC B-17). Both components must be integers in
    /// `0...UInt32.max`; noninteger or out-of-range components throw `storage`.
    ///
    /// nil says only that no stamp row is there. It does not say the database
    /// is new: an initialized database whose stamp row is missing reads nil too
    /// (S-195 item 5). Whether a database is new is decided by
    /// `EstateDatabaseClassifier`, from the tables and the PersistenceKit ledger, before any
    /// store opens on it.
    public func readIfPresent() async throws -> EstateFormatVersion? {
        let registered: Int
        do { registered = try await storage.currentSchemaVersion(for: "GLKEstateFormat") }
        catch { throw EstateFormatError.storage(reason: String(describing: error)) }
        do { try await storage.openExisting(schema: Self.declaration(atLedger: registered)) }
        catch {
            // Unregistered: an absent table (or one that does not validate) is
            // the unstamped case B-17 names, never a storage failure.
            if registered == 0 { return nil }
            throw EstateFormatError.storage(reason: String(describing: error))
        }
        let rows: [StorageRow]
        do { rows = try await storage.rowStore.query(
            table: "glk_estate_format",
            where: .eq(
                Column(table: "glk_estate_format", name: "id"),
                .text(Self.singletonID)
            ),
            orderBy: [], limit: 1, offset: nil)
        } catch {
            if registered == 0 { return nil }
            throw EstateFormatError.storage(reason: String(describing: error))
        }
        guard let row = rows.first else {
            if registered == 0 { return nil }
            throw EstateFormatError.storage(reason: "registered singleton row is missing")
        }
        guard
            case let .int(major)? = row["major"],
            case let .int(minor)? = row["minor"]
        else { throw EstateFormatError.storage(reason: "singleton row is malformed") }
        // Match Rust's u32 format components before constructing Swift's Int-based version.
        guard let major = UInt32(exactly: major) else {
            throw EstateFormatError.storage(reason: "estate-format major out of range")
        }
        guard let minor = UInt32(exactly: minor) else {
            throw EstateFormatError.storage(reason: "estate-format minor out of range")
        }
        return EstateFormatVersion(major: Int(major), minor: Int(minor))
    }

    /// Stamp a format only after a fresh provision or a verified migration.
    public func stamp(_ version: EstateFormatVersion, now: Date) async throws {
        try await storage.migrate(to: Self.schemaDeclaration)
        _ = try await storage.rowStore.upsert(
            table: "glk_estate_format",
            values: [
                "id": .text(Self.singletonID),
                "major": .int(Int64(version.major)),
                "minor": .int(Int64(version.minor)),
                "updated_at": .timestamp(now),
            ],
            conflictColumns: ["id"]
        )
    }

    /// Require the current format without writing or migrating the estate.
    public func requireCurrent() async throws {
        guard let found = try await readIfPresent() else {
            throw EstateFormatError.migrationRequired(current: .current)
        }
        guard found == .current else {
            throw EstateFormatError.unsupported(found: found, current: .current)
        }
    }
}
