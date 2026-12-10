// MiniLLMSubjectProducer+Classify.swift
//
// How the Apple subject rider classifies the errors its session throws: the
// service's moment (including the Neural Engine having no resources, and an
// error graph too large to search) is `.unavailable` (the sweep waits), every
// other error is `.refused` (the sweep marks the drawer).

import Foundation

#if canImport(FoundationModels)
import FoundationModels

@available(macOS 26.0, iOS 26.0, *)
extension MiniLLMSubjectProducer {

    /// Classifies any error the session throws. Apart from the deadline's own
    /// `.unavailable` (below), only the service's moment is `.unavailable`,
    /// which makes the sweep wait: a rate limit, too many
    /// concurrent requests, a timeout, missing assets, cancellation of the
    /// task (e.g. at shutdown), and the Neural Engine having no resources
    /// anywhere in the underlying error graph (S-620), none of which is an
    /// answer about the drawer. An error graph too large to search to its end
    /// is also `.unavailable`: it cannot rule out the Neural Engine's moment.
    /// A `SubjectProducerError` (the deadline's `.unavailable`) passes through; macOS 27's
    /// `LanguageModelError` and macOS 26's `GenerationError` are classified by
    /// their own cases. Every other error, named or not, is a refusal with its
    /// text as the reason, so the sweep marks the drawer and the lane drains.
    static func classify(_ error: any Error) -> SubjectProducerError {
        if let producerError = error as? SubjectProducerError {
            return producerError
        }
        if error is CancellationError || neuralEngineMayHaveNoResources(error) {
            return .unavailable(reason: "\(error)")
        }
        if #available(macOS 27.0, iOS 27.0, *), let modelError = error as? LanguageModelError {
            return classify(modelError)
        }
        if let generationError = error as? LanguageModelSession.GenerationError {
            return classify(generationError)
        }
        return .refused(reason: "\(error)")
    }

    /// Only the service's moment (missing assets, a rate limit, too many
    /// concurrent requests) is `.unavailable`, which makes the sweep wait;
    /// every other case, unknown ones included, is a refusal that marks the
    /// drawer.
    static func classify(_ error: LanguageModelSession.GenerationError) -> SubjectProducerError {
        switch error {
        case .assetsUnavailable, .rateLimited, .concurrentRequests:
            return .unavailable(reason: "\(error)")
        default:
            return .refused(reason: "\(error)")
        }
    }

    /// `classify` for macOS 27's `LanguageModelError`: a rate limit or a
    /// timeout is the service's moment (`.unavailable`); every other case,
    /// unknown ones included, is a refusal that marks the drawer.
    @available(macOS 27.0, iOS 27.0, *)
    static func classify(_ error: LanguageModelError) -> SubjectProducerError {
        switch error {
        case .rateLimited, .timeout:
            return .unavailable(reason: "\(error)")
        default:
            return .refused(reason: "\(error)")
        }
    }

    /// The Neural Engine's error domain, as bridged into `NSError`.
    private static let neuralEngineDomain = "com.apple.appleneuralengine"

    /// The Neural Engine's "no ANE resources (transient; retry)" code.
    private static let neuralEngineNoResourcesCode = 54

    /// How many distinct errors the walk visits at most. The live guardrail
    /// chain is six links deep: `FoundationModels.LanguageModelError` -1, then
    /// (under `NSMultipleUnderlyingErrorsKey`) `com.apple.SensitiveContentAnalysisML`
    /// 15, then, each under the previous one's `NSUnderlyingErrorKey`,
    /// `SensitiveContentAnalysisML.CombinedTextSanitizerBackend.BackendError` 1,
    /// `ModelManagerServices.ModelManagerError` 1001,
    /// `ModelManagerServices.InferenceError` 2007 and `com.apple.appleneuralengine`
    /// 54 (the shape
    /// `MiniLLMSubjectProducerANETests.gateHLiveChainWithANENoResourcesIsUnavailable`
    /// pins). 256 leaves room for wide and nested graphs
    /// while still bounding one that never ends (a `userInfo` that mints a new
    /// error on every read). A 257th distinct error answers "may have no
    /// resources": a search cut short is never a definite no.
    private static let underlyingErrorVisitLimit = 256

    /// Whether the error itself, or any error reachable from it through
    /// `userInfo[NSUnderlyingErrorKey]` and `userInfo[NSMultipleUnderlyingErrorsKey]`,
    /// is the Neural Engine's no-resources code, or the graph is too large to
    /// rule that out. Each distinct error is visited once, the walk ends when
    /// the queue empties (false) or when a 257th distinct error turns up
    /// (true, so unavailable). Visited errors are held in `visited` for the whole walk so
    /// that no `ObjectIdentifier` in `seen` outlives its error and is reused by
    /// a newly minted one.
    private static func neuralEngineMayHaveNoResources(_ error: any Error) -> Bool {
        var pending: [NSError] = [error as NSError]
        var next = 0
        var seen = Set<ObjectIdentifier>()
        var visited: [NSError] = []
        while next < pending.count {
            let current = pending[next]
            next += 1
            guard !seen.contains(ObjectIdentifier(current)) else { continue }
            guard visited.count < underlyingErrorVisitLimit else { return true }
            seen.insert(ObjectIdentifier(current))
            visited.append(current)
            if current.domain == neuralEngineDomain, current.code == neuralEngineNoResourcesCode {
                return true
            }
            if let underlying = current.userInfo[NSUnderlyingErrorKey] as? NSError {
                pending.append(underlying)
            }
            if let multiple = current.userInfo[NSMultipleUnderlyingErrorsKey] as? [any Error] {
                pending.append(contentsOf: multiple.map { $0 as NSError })
            }
        }
        return false
    }
}
#endif
