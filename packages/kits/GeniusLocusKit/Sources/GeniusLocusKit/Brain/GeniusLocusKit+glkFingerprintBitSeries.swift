import Foundation
import LocusKit
import SubstrateTypes

public extension GeniusLocusKit {

    /// Returns a time-bucketed bit series for one bit position of the
    /// composite fingerprint for the given estate.
    ///
    /// Forwards to `DrawerStore.fingerprintBitSeries(bit:bucketSeconds:
    /// bucketCount:endingAt:)`. Each element of the result is `true` if
    /// any non-tombstoned drawer captured in that bucket had the given bit
    /// set in its fingerprint, and `false` otherwise.
    ///
    /// - Parameters:
    ///   - handle: Open estate handle.
    ///   - bit: Bit position in `[0, 255]`.
    ///   - bucketSeconds: Width of each time bucket in seconds (≥ 1).
    ///   - bucketCount: Number of buckets to return (≥ 1).
    ///   - endingAt: The closed right edge of the last bucket; buckets
    ///     extend backwards in time from this date.
    /// - Returns: Array of `bucketCount` Bool values, index 0 = oldest.
    /// - Throws: `.estateNotOpen`, `.invalidContent` on invalid parameters,
    ///   or underlying storage errors.
    func glkFingerprintBitSeries(
        in handle: EstateHandle,
        bit: Int,
        bucketSeconds: Int,
        bucketCount: Int,
        endingAt: Date
    ) async throws -> [Bool] {
        let store = try await ensureFingerprintStore(for: handle)
        return try await store.fingerprintBitSeries(
            bit: bit,
            bucketSeconds: bucketSeconds,
            bucketCount: bucketCount,
            endingAt: endingAt
        )
    }
}
