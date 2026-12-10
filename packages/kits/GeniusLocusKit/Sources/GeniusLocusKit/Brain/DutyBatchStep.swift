// DutyBatchStep.swift
//
// The steps of a duty (its batch, its census count, its queue calls) whose
// failure is reported as one estate failure naming the duty and the step,
// matching Rust's `duty_failure` (rust/src/brain/duty_queue.rs).

/// One step of a duty: a batch step, a census step of `countDutyDebt`, or a
/// queue step of `enqueueDuty` and `drainDuty`. A failure of the step is
/// thrown as `GeniusLocusKitError.underlyingEstateFailure` whose reason is
/// `"duty <kind>: <label>: <error>"`, or `"duty <kind>: <error>"` for a step
/// with no label, where `<kind>` is the duty's wire name (`DutyKind.rawValue`).
enum DutyBatchStep: Sendable {
    // Batch steps (`runDutyBatch`).
    case spanEncodeBatch
    case spanDebt
    case centroidRebuild
    case factsBackfill
    case roomTopics
    case latticeBatch
    case wingLexicon
    case retrainBasis
    // Census steps (`countDutyDebt`). `debtCount` is span-encode's or
    // subject-backfill's count.
    case debtCount(DutyKind)
    case centroidDebt
    case upgradeDebt
    case roomTopicDebt
    case latticeDebt
    case latticeUpgradeDebt
    case wingLexiconDebt
    case retrainDebt
    // Queue steps, any duty.
    case pendingCount(DutyKind)
    case payload(DutyKind)
    case send(DutyKind)
    case drain(DutyKind)

    /// The duty the step belongs to.
    var kind: DutyKind {
        switch self {
        case .spanEncodeBatch, .spanDebt, .centroidRebuild, .centroidDebt: .spanEncode
        case .factsBackfill: .factsBackfill
        case .roomTopics, .roomTopicDebt: .roomTopics
        case .latticeBatch, .latticeDebt, .latticeUpgradeDebt: .latticeScore
        case .wingLexicon, .wingLexiconDebt: .wingLexicon
        case .retrainBasis, .retrainDebt: .retrainBasis
        case .upgradeDebt: .factExtraction
        case .debtCount(let kind), .pendingCount(let kind), .payload(let kind), .send(let kind), .drain(let kind):
            kind
        }
    }

    /// The step's name in the failure text; nil where the duty's batch has
    /// one step.
    var label: String? {
        switch self {
        case .spanEncodeBatch, .factsBackfill, .retrainBasis: nil
        case .spanDebt: "span debt"
        case .centroidRebuild: "centroid rebuild"
        case .roomTopics: "room topics"
        case .latticeBatch: "lattice batch"
        case .wingLexicon: "wing lexicon"
        case .debtCount: "debt count"
        case .centroidDebt: "centroid debt"
        case .upgradeDebt: "upgrade debt"
        case .roomTopicDebt: "room topic debt"
        case .latticeDebt: "lattice debt"
        case .latticeUpgradeDebt: "lattice upgrade debt"
        case .wingLexiconDebt: "wing lexicon debt"
        case .retrainDebt: "retrain debt"
        case .pendingCount: "pending count"
        case .payload: "payload"
        case .send: "send"
        case .drain: "drain"
        }
    }

    /// The error a failure of this step throws. Every error is wrapped, a
    /// `GeniusLocusKitError` included, as Rust does. A `CancellationError` is
    /// returned unchanged: cancelling a batch is not a batch failure.
    func failure(_ error: any Error) -> any Error {
        if error is CancellationError { return error }
        let detail = String(describing: error)
        let reason = label.map { "duty \(kind.rawValue): \($0): \(detail)" } ?? "duty \(kind.rawValue): \(detail)"
        return GeniusLocusKitError.underlyingEstateFailure(reason: reason)
    }

    /// Runs `body`; an error it throws is rethrown as `failure(error)`.
    /// `isolation` lets an actor caller pass a closure isolated to itself.
    func run<T>(isolation: isolated (any Actor)? = #isolation, _ body: () async throws -> T) async throws -> T {
        do {
            return try await body()
        } catch {
            throw failure(error)
        }
    }
}
