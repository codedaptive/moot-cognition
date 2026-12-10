// The test-only switch that lets fact extraction run on a kit.

import Foundation

extension GeniusLocusKit {

    /// The test-only switch: sets the build permit and stores
    /// `feature_preference.fact-extraction` enabled, so fact extraction runs
    /// on this kit. The shipped build never calls it.
    @_spi(Testing)
    public func permitFactExtractionForTesting(for handle: EstateHandle, now: Date) async throws {
        factExtractionBuildPermit = true
        try await setWorkerPreferenceJSON(key: EstateSettingKeys.featurePreferencePrefix + FactDerivationAdapter.taskID,
            value: #"{"taskId":"fact-extraction","enabled":true}"#, for: handle, now: now)
    }
}
