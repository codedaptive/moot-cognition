// GeniusLocusKit+activationEncoderSpec.swift
//
// The record read of span-encoder activation
// (`activateSpanEncoder(for:seedIfAbsent:encoderMaker:)`): the active
// `encoder_models` row as the spec the load is built from.

import CorpusKit
import LocusKit

extension GeniusLocusKit {

    /// The spec of `handle`'s active `encoder_models` row
    /// (`activeEncoderModelRecord(for:)`), or `nil` when activation stops
    /// here. No active row: `nil`, and the lane-off line "no active encoder
    /// recorded" (`logEncoderLaneOff`, once per open). A handle whose storage
    /// is gone (`GeniusLocusKitError.estateNotOpen`): `nil` with no log, since
    /// there is no open to hold the lane-off record for and recording it
    /// would leak the handle past its close. Any other read failure: `nil`,
    /// and the lane-off line naming the error.
    func activationEncoderSpec(for handle: EstateHandle) async -> EncoderModelSpec? {
        do {
            guard let row = try await activeEncoderModelRecord(for: handle) else {
                logEncoderLaneOff(handle, reason: "no active encoder recorded")
                return nil
            }
            return EncoderModelSpec(row: row)
        } catch GeniusLocusKitError.estateNotOpen {
            return nil
        } catch {
            logEncoderLaneOff(handle, reason: "active encoder record unreadable (\(String(describing: error)))")
            return nil
        }
    }
}
