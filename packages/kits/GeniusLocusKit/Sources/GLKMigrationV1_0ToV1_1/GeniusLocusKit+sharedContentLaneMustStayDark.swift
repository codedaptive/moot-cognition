// GeniusLocusKit+sharedContentLaneMustStayDark.swift

import CorpusKit
import CorpusKitProviders
import Foundation
import MootProductIdentity
import GeniusLocusKit
import LocusKit
import OSLog
import PersistenceKit
import SynapseKit

public extension GeniusLocusKit {
    /// Whether the estate's Corpus lane must stay DARK:
    ///   - a legacy copy lane is present and the migration record has not
    ///     reached `verified`; or
    ///   - a migration record EXISTS whose recorded ensemble fingerprint
    ///     differs from `wiredFingerprint` (an obsolete configuration —
    ///     the estate enters a follow-on upgrade instead of being trusted
    ///     as complete).
    /// LocusKit recall is unaffected either way.
    func sharedContentLaneMustStayDark(
        storage: any Storage, wiredFingerprint: String? = nil
    ) async -> Bool {
        try? await storage.migrate(to: SharedContentMigrationStore.schemaDeclaration)
        do {
            if let record = try await SharedContentMigrationStore(storage: storage).load() {
                // A record is authoritative after schema retirement. Absent
                // legacy tables are not a valid detection probe at that point.
                if record.state.ordinal < SharedContentMigrationState.verified.ordinal {
                    return true
                }
                if let wiredFingerprint, record.ensembleFingerprint != wiredFingerprint {
                    return true
                }
                return false
            }
        } catch { return true }
        do {
            // Current estates deliberately have no historical record and no
            // chunks table. Trust the core format stamp before consulting the
            // legacy structural detector.
            if try await EstateFormatStore(storage: storage).readIfPresent() == .current {
                return false
            }
        } catch { return true }
        do {
            return try await SharedContentMigrationDetection.detectLegacyLayout(
                storage: storage) != nil
        } catch { return true }
    }
}
