import Foundation
import CorpusKit
import LocusKit
@testable import GeniusLocusKit

public extension GeniusLocusKit {
    func openFakeEstate(spec: EncoderModelSpec) throws -> EstateHandle {
        // ManifestValues' memberwise initializer only constructs data; it opens no estate.
        let manifest = ManifestValues(
            manifestVersion: "1", schemaVersion: "1",
            estateUUID: "00000000-0000-0000-0000-000000000001", estateName: "test",
            ownerIdentifier: "test", latticeCitation: "test", frameworkProfile: "test",
            frameworkProfileDefinition: "{}", zoomWindowLow: 0, zoomWindowHigh: 1,
            accessPosture: 0, provenanceDefaults: 0, activeStorageMode: 0, tablesPresent: "",
            createdAt: Date(timeIntervalSince1970: 0), lastModified: Date(timeIntervalSince1970: 0),
            bitmapLayoutVersion: "1", provenanceBitmapVersion: "1", federationGroupID: nil,
            miningPatternsHash: nil, tinyModelID: nil, tinyModelTrainingCorpusSize: nil,
            operationalBitmapLayouts: nil)
        let handle = try EstateHandle(manifest: manifest)
        storages[handle] = GLKInertStorage(estateID: handle.estateUUID)
        assignDerivedRebuildGeneration(handle)
        let row = EncoderModelRow(
            modelID: spec.modelID, modelVersion: spec.modelVersion, dim: spec.dim,
            queryPrefix: spec.queryPrefix, docPrefix: spec.docPrefix,
            pooling: spec.pooling == .cls ? .cls : .mean, tokenizerHash: spec.tokenizerHash,
            windowWords: spec.windowWords, overlapDivisor: spec.overlapDivisor,
            maxSpans: spec.maxSpans, maxSequence: spec.maxSequence, isActive: true)
        testActiveEncoderModelRecord = { _ in row }
        return handle
    }

    func fakeLaterOpen(_ handle: EstateHandle) {
        assignDerivedRebuildGeneration(handle)
    }

    func fakeClose(_ handle: EstateHandle) {
        storages[handle] = nil
        derivedRebuildGenerations[handle] = nil
    }
}
