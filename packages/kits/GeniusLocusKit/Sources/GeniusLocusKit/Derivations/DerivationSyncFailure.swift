import Foundation
import PersistenceKit

/// A derivation-observer failure: withheld, queued for retry, or abandoned, reported instead of swallowed.
public enum DerivationSyncFailure: Sendable, Equatable {
    /// The outbound authorizer threw on an observed insert/update; the change was withheld, never retracted.
    case authorizerError(table: String, rowKey: UUID?, event: StorageEvent, detail: String)
    /// A source-indexed retraction scan failed; the source is queued and retried.
    case retractionLookupFailed(table: String, sourceID: String, attempt: Int, detail: String)
    /// stream. `attempts` counts the source's failed scans. Reported once per pending source.
    case retractionAbandoned(table: String, sourceID: String, attempts: Int)
}
