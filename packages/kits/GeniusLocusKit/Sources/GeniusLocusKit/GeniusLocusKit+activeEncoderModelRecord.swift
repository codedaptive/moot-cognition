// GeniusLocusKit+activeEncoderModelRecord.swift
//
// The active encoder_models row of an estate (encoder activation: GeniusLocusKit+EncoderActivation.swift).

import Foundation
import MootProductIdentity
import OSLog
import CorpusKit
import LocusKit
import CorpusKitProviders

public extension GeniusLocusKit {

    // MARK: - Activation

    /// The active `encoder_models` row for `handle`, read strictly: `nil`
    /// when the registry holds no active row, and a throw when the estate's
    /// storage is not open (`GeniusLocusKitError.estateNotOpen`) or the
    /// registry read fails. There is no substitute model: a caller that gets
    /// `nil` or an error has no encoder for this estate.
    ///
    /// When the `testActiveEncoderModelRecord` seam is set, its answer is
    /// returned before `storages` is read, so a handle with no open storage
    /// does not throw `estateNotOpen`.
    func activeEncoderModelRecord(for handle: EstateHandle) async throws -> EncoderModelRow? {
        if let read = testActiveEncoderModelRecord { return try await read(handle) }
        guard let storage = storages[handle] else {
            throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID)
        }
        return try await EncoderModelStore(storage: storage).active()
    }
}
