// GeniusLocusKit+seedEncoderRowAtOpen.swift
//
// The seed step of span-encoder activation at estate open
// (`activateSpanEncoder(for:seedIfAbsent:encoderMaker:)` with
// `seedIfAbsent: true`).

import CorpusKitProviders
import OSLog

extension GeniusLocusKit {

    /// Seed the bundled encoder as the active `encoder_models` row when the
    /// estate holds none (`seedDefaultEncoderModelIfAbsent(for:)`), so an
    /// estate whose manifest names the encoder is encoder-active from its
    /// first open (ruling 2026-09-04: upgrade never creates content; seeding
    /// belongs to provision and serve). An estate with an active row keeps
    /// it. Never throws: a seed logs one info line, a failure (a closed
    /// handle included) logs one warning, and activation then reads the
    /// registry as it stands.
    func seedEncoderRowAtOpen(for handle: EstateHandle) async {
        do {
            if try await seedDefaultEncoderModelIfAbsent(for: handle) {
                Self.encoderLog.info(
                    "encoder: seeded \(EncoderModelSeed.modelID, privacy: .public) as the active encoder_models row (estate: \(handle.estateUUID, privacy: .public))"
                )
            }
        } catch {
            Self.encoderLog.warning(
                "encoder: could not seed the default encoder_models row (\(String(describing: error), privacy: .public)); activation reads the registry as it stands (estate: \(handle.estateUUID, privacy: .public))"
            )
        }
    }
}
