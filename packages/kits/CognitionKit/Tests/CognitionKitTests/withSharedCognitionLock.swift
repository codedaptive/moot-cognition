// withSharedCognitionLock.swift
//
// The shared mode of the CognitionKit test lock (CognitionTestLock.swift).

import Foundation

/// Shared: emit without changing Intellectus or inspecting its sink.
/// Releases on both return and throw.
func withSharedCognitionLock<R>(
    _ body: () async throws -> R
) async throws -> R {
    await cognitionTestMutex.acquire(exclusive: false)
    do {
        let result = try await body()
        await cognitionTestMutex.release(exclusive: false)
        return result
    } catch {
        await cognitionTestMutex.release(exclusive: false)
        throw error
    }
}
