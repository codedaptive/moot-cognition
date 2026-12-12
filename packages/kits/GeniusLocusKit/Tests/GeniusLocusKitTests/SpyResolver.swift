// SpyResolver.swift
// The model-directory resolver the encoder activation suites share; design
// notes in EncoderActivationTests.swift.

import Foundation
import GeniusLocusKit

/// Resolver that records every model id requested and returns nil (no
/// model directory on this device). Used to prove activation read the
/// seeded row id rather than the floor model id.
final class SpyResolver: ModelDirectoryResolving, @unchecked Sendable {
    private let lock = NSLock()
    private var _requested: [String] = []

    var requested: [String] {
        lock.lock(); defer { lock.unlock() }
        return _requested
    }

    func encoderModelDirectory(for modelID: String) -> URL? {
        lock.lock(); defer { lock.unlock() }
        _requested.append(modelID)
        return nil
    }
}
