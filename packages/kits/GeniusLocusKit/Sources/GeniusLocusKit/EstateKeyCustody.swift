import Foundation

/// Database-key operations used by the open decision. The internal seam keeps
/// production on the Keychain while tests use memory without saving any item
/// to a Keychain (S-324, R-326). A nil group searches every accessible group on
/// reads and deletes; writes with nil use the default group.
protocol EstateKeyCustody: Sendable {
    /// Read without creating, rejecting malformed bytes with a posture error.
    func probeExistingKey(account: String, accessGroup: String?) throws -> Data?

    /// Check item presence without validating its key bytes.
    func keyItemExists(account: String, accessGroup: String?) throws -> Bool

    /// Load without creating, returning nil only when no item exists.
    func loadExistingKey(account: String, accessGroup: String?) throws -> Data?

    /// Load the existing key, throwing the store's fix-it when it cannot be used.
    func loadKey(account: String, accessGroup: String?) throws -> Data

    /// Create the first key, refusing an account that already holds an item.
    func createFirstKey(account: String, accessGroup: String?) throws -> Data

    /// Store an existing key without overwriting an occupied account.
    func storeKey(_ key: Data, account: String, accessGroup: String?) throws

    /// Delete the account's item; a missing item is success.
    func deleteKey(account: String, accessGroup: String?) throws
}
