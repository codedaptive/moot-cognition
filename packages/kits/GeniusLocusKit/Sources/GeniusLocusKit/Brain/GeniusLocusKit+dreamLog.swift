
import Foundation
import MootProductIdentity
import OSLog
import PersistenceKit
import PersistenceKitSQLite
import PersistenceKitInMemory
import QueueKit
import SubstrateTypes
import LocusKit

internal extension GeniusLocusKit {
    /// Logger for dreaming queue events (fleet-standard subsystem/category).
    /// `internal` so GeniusLocusKit+drainDreamingItems.swift (same module, different file) can
    /// reference `Self.dreamLog` without a per-file logger duplicate.
    static var dreamLog: Logger {
        Logger(subsystem: MootProductIdentity.Logging.subsystem, category: "GeniusLocusKit")
    }
}
