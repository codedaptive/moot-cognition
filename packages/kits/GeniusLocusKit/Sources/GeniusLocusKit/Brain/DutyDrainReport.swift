import Foundation
import CorpusKitProviders
import LocusKit
import MootProductIdentity
import OSLog
import QueueKit
import SubstrateTypes

/// What one `drainDuty` call did.
public struct DutyDrainReport: Sendable, Equatable {
    public let kind: DutyKind
    /// Jobs claimed and run on the duty's stream.
    public let jobsRun: Int
    /// Units the batches paid: drawers encoded, subjects written, facts rows
    /// written, sources settled by extraction, or 1 per completed retrain
    /// (0 for a degraded one).
    public let unitsPaid: Int
    /// Debt still owed after the drain; for the retrain, 1 while a retrain
    /// is owed (`basisRetrainOwed`).
    public let remainingDebt: Int
    public var madeProgress: Bool = false
    /// Drawers the drain's batch settled as refused. For subjectBackfill it
    /// is the sweep's `SubjectBackfillReport.refused`; 0 for every other duty.
    public var refused: Int = 0
    /// Producer outputs the drain's batch skipped unmarked. For
    /// subjectBackfill it is the sweep's
    /// `SubjectBackfillReport.skippedInadmissible`; 0 for every other duty.
    public var skippedInadmissible: Int = 0
    /// Nothing was claimed because another live holder has the duty stream's
    /// claim lease, or, for fact extraction, no batch could be prepared
    /// because another holder has its drain lease (a dead process leaves a
    /// fresh lease for one TTL). The drainer stood down; a settle loop waits
    /// out the TTL instead of reading this as settled.
    public var leaseHeld: Bool = false
}
