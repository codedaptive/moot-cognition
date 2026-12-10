import Foundation
import CorpusKitProviders
import LocusKit
import MootProductIdentity
import OSLog
import QueueKit
import SubstrateTypes

public extension GeniusLocusKit {
    /// Queue every resident duty the estate currently owes. Called from
    /// `signalTick` so the resident's cadence pays debt through the queue.
    /// The retrain is queued while the census says it is owed, unless the
    /// last retrain on this open degraded (`lastReindexCompleted` false): a
    /// degraded retrain stays owed but is not retried on every tick. A
    /// completed retrain settles the census to 0 until a write dirties it.
    func enqueueOwedDuties(in handle: EstateHandle, now: Date) async throws {
        for kind in DutyKind.residentDuties {
            if kind == .retrainBasis {
                guard lastReindexCompleted[handle] != false,
                      try await dutyDebt(kind, in: handle, now: now) > 0 else { continue }
            }
            _ = try await enqueueDuty(kind, in: handle, now: now)
        }
    }
}
