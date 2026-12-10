import Foundation
import FactExtractionKit
import LatticeLib
import QueueKit
import SubstrateTypes
import LocusKit
import PersistenceKit

public extension GeniusLocusKit {
    /// Every stored feature and device-execution preference row, with the
    /// defaults (`FeaturePreference.absent(taskID:)`) filled in for the two
    /// known tasks.
    func workerPreferences(for handle: EstateHandle) async throws -> [String: String] {
        let table = try preferenceTable(for: handle)
        var values = try await table.settings(prefix: EstateSettingKeys.featurePreferencePrefix)
        values.merge(try await table.settings(prefix: EstateSettingKeys.deviceExecutionPrefix)) { _, stored in stored }
        for task in ["fact-extraction", "lattice-score"] {
            let key = "feature_preference." + task
            if values[key] == nil {
                values[key] = String(decoding: try JSONEncoder().encode(FeaturePreference.absent(taskID: task)), as: UTF8.self)
            }
            if let config = preferredWorkerConfigurations[handle] {
                let key = "device_execution." + config.localDeviceID + "." + task
                if values[key] == nil {
                    values[key] = String(decoding: try JSONEncoder().encode(DeviceExecutionPreference(
                        deviceID: config.localDeviceID, taskID: task, localBudget: config.resourceClass)), as: UTF8.self)
                }
            }
        }
        return values
    }
}
