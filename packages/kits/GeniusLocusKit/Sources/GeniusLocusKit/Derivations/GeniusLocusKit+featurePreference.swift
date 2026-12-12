import Foundation
import FactExtractionKit
import LatticeLib
import QueueKit
import SubstrateTypes
import LocusKit
import PersistenceKit

public extension GeniusLocusKit {
    /// Shared feature disable is meaningful even on a device with no catalog.
    /// Read from the preferences table's `feature_preference.<taskId>` row;
    /// an absent row reads as `FeaturePreference.absent(taskID:)`.
    func featurePreference(taskID: String, for handle: EstateHandle) async throws -> FeaturePreference {
        let raw = try await preferenceTable(for: handle).setting(EstateSettingKeys.featurePreferencePrefix + taskID)
        return try raw.map { try JSONDecoder().decode(FeaturePreference.self, from: Data($0.utf8)) }
            ?? FeaturePreference.absent(taskID: taskID)
    }

    /// Store a feature preference in the preferences table's
    /// `feature_preference.<taskId>` row; `now` stamps it. A close, or a
    /// close and reopen, during the row write throws
    /// `GeniusLocusKitError.estateNotOpen` and marks no census: the row stays
    /// written.
    func setFeaturePreference(_ preference: FeaturePreference, for handle: EstateHandle, now: Date) async throws {
        guard !preference.taskID.isEmpty else { throw DerivationStoreError.invalid("empty task") }
        try preference.upgradePolicy.validate(taskID: preference.taskID, estateID: handle.estateUUID.uuidString.lowercased())
        let table = try preferenceTable(for: handle)
        let openGeneration = derivedRebuildGenerations[handle] // read before any await
        let raw = String(decoding: try JSONEncoder().encode(preference), as: UTF8.self)
        try await table.setSetting(EstateSettingKeys.featurePreferencePrefix + preference.taskID, to: raw, now: now)
        guard isStillOpen(handle, since: openGeneration) else {
            throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID)
        }
        dutyBatchRan(.factExtraction, in: handle)
        dutyBatchRan(.latticeScore, in: handle)
    }
}
