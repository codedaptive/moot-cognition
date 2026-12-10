// UnifiedAuditLog+logger.swift

import Foundation
import MootProductIdentity
import SubstrateKernel
import OSLog
import SubstrateTypes

// MARK: - Logger

extension UnifiedAuditLog {
    /// Module logger. Held as a static so callers do not allocate a
    /// new logger per access. Subsystem `com.mootx01.kit`, category
    /// `GeniusLocusKit.UnifiedAuditLog`.
    static let logger = Logger(
        subsystem: MootProductIdentity.Logging.subsystem,
        category: "GeniusLocusKit.UnifiedAuditLog"
    )
}
