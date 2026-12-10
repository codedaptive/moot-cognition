import CryptoKit
import FactExtractionKit
import Foundation
import LocusKit
import SubstrateKernel

public extension GeniusLocusKit {
    /// The single activation point for a fact-extractor recipe. Re-registering
    /// the unchanged active recipe attaches the runtime without creating new
    /// debt; changing the active recipe clears bit 28 estate-wide.
    @discardableResult
    func activateFactExtractor(
        _ extractor: any FactExtractor,
        recipeID: String,
        for handle: EstateHandle
    ) async throws -> Int {
        guard !recipeID.isEmpty else {
            throw GeniusLocusKitError.underlyingEstateFailure(
                reason: "fact extractor recipeID must not be empty")
        }
        guard let storage = storages[handle] else {
            throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID)
        }
        // `modelID@modelVersion` is every fact envelope's `packageId`.
        try GeniusLocusKitError.requireASCII("\(extractor.spec.modelID)@\(extractor.spec.modelVersion)", setting: "packageId")
        // The recipe id roots every fact envelope's `providerRecipeId`, and
        // `providerID:modelID:modelVersion` is its `qualityProfileId`
        // (`FactDerivationAdapter.qualityProfileID`): refused here, naming
        // the setting, rather than at every envelope build.
        try GeniusLocusKitError.requireASCII(recipeID, setting: "recipeId")
        try GeniusLocusKitError.requireASCII(extractor.spec.providerID, setting: "providerId")
        let recipeID = Self.factWorkflowRecipe(recipeID, spec: extractor.spec,
            executionIdentity: extractor.executionIdentity,
            capabilities: (extractor as? any ShapedFactExtractor)?.shapeCapabilities(),
            qualifier: factQualifiers[handle], policy: factQualificationPolicies[handle],
            languageHint: factQualificationLanguages[handle])
        let registry = FactExtractorModelStore(storage: storage)
        // ADR-037: a template library must keep every bit this estate has
        // recorded. Checked before any registry write so a refusal leaves the
        // registry, bit 28 and the registered extractor untouched.
        if let library = extractor.templateLibrary {
            do {
                try library.validate(recordedBits: try await registry.recordedTemplateBits())
            } catch let refusal as FactTemplateLibraryError {
                throw GeniusLocusKitError.templateLibraryRefused(refusal)
            }
        }
        let desired = FactExtractorModelRow(recipeID: recipeID, spec: extractor.spec)
        if let active = try await registry.active(), active == FactExtractorModelRow(
            recipeID: desired.recipeID, providerID: desired.providerID,
            modelID: desired.modelID, modelVersion: desired.modelVersion,
            schemaVersion: desired.schemaVersion, extractorKind: desired.extractorKind,
            maximumInputCharacters: desired.maximumInputCharacters,
            maximumFactsPerSource: desired.maximumFactsPerSource, isActive: true
        ) {
            try await Self.recordTemplateBits(of: extractor, recipeID: recipeID, in: registry)
            factExtractors[handle] = extractor
            factExtractorRecipeIDs[handle] = recipeID
            return 0
        }
        let preference = try await featurePreference(taskID: FactDerivationAdapter.taskID, for: handle)
        try await registry.upsert(desired, preserveCompleted: preference.upgradePolicy.mode == .selectedSources)
        let cleared = try await registry.activate(recipeID: recipeID, preserveCompleted: preference.upgradePolicy.mode == .selectedSources)
        // Clearing bit 28 is a bitmap write the audit log does not carry, so
        // the duty census would keep answering the debt it counted before the
        // switch and the duty would never queue the re-extraction: the next
        // count is taken fresh, as after a batch.
        dutyBatchRan(.factExtraction, in: handle)
        try await Self.recordTemplateBits(of: extractor, recipeID: recipeID, in: registry)
        factExtractors[handle] = extractor
        factExtractorRecipeIDs[handle] = recipeID
        return cleared
    }

    /// Records the extractor's template-to-bit table on its recipe row so the
    /// next library is checked against it (ADR-037). No-op without a library.
    private static func recordTemplateBits(of extractor: any FactExtractor, recipeID: String,
                                           in registry: FactExtractorModelStore) async throws {
        guard let library = extractor.templateLibrary else { return }
        try await registry.recordTemplateBits(recipeID: recipeID, bits: library.templateBits)
    }
}

private extension FactExtractorModelRow {
    init(recipeID: String, spec: FactExtractorModelSpec) {
        self.init(
            recipeID: recipeID, providerID: spec.providerID,
            modelID: spec.modelID, modelVersion: spec.modelVersion,
            schemaVersion: spec.schemaVersion, extractorKind: spec.extractorKind.rawValue,
            maximumInputCharacters: spec.maximumInputCharacters,
            maximumFactsPerSource: spec.maximumFactsPerSource)
    }
}
