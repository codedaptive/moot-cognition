import FactExtractionKit
import Foundation
import GeniusLocusKit
import LocusKit
import PersistenceKit

public extension GLKMigrationCatalog {
    /// Re-projects the stored template facts of an estate opened for
    /// migration against `library`, the installed selector package's template
    /// library. Idempotent; see `TemplateFactReprojection`.
    static func reprojectTemplateFacts(kit: GeniusLocusKit, handle: EstateHandle,
                                       library: FactTemplateLibrary) async throws -> TemplateFactReprojectionReport {
        try await TemplateFactReprojection.run(storage: try await kit.migrationStorage(for: handle), library: library)
    }
}
