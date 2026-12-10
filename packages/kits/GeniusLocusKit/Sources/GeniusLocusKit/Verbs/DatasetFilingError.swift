import Foundation
import LocusKit
import PersistenceKit

/// Stage-specific filing failures preserve ARIA's existing response contract
/// while keeping the create/append/capture rollback inside the GLK boundary.
public enum DatasetFilingError: Error, LocalizedError {
    case storageUnavailable(String)
    case createFailed(String)
    case appendFailed(String)
    case handleFailed(String)

    public var errorDescription: String? {
        switch self {
        case .storageUnavailable(let detail): return detail
        case .createFailed(let detail): return detail
        case .appendFailed(let detail): return detail
        case .handleFailed(let detail): return detail
        }
    }
}
