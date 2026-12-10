// The lease-aware reclaim of orphaned duty claims: run once per mount of a
// durable duty queue (`ensureDreamingQueue`) and by `reclaimStaleDutyJobs`.

import QueueKit

extension GeniusLocusKit {
    /// lease this call can take (`DutyClaimLease`): no live holder has it,
    /// asked for, or whose reclaim fails, is logged and skipped. Returns the
    /// count reclaimed.
    @discardableResult
    func reclaimDutyClaims(_ handle: EstateHandle, queue: QueueKit) async -> Int {
        var total = 0
        for kind in DutyKind.allCases {
            switch await acquireDutyClaimLease(kind, in: handle) {
            case .heldByOther:
                continue
            case .unavailable(let reason):
                Self.dreamLog.error(
                    "duty \(kind.rawValue, privacy: .public) claim lease unavailable, claims not reclaimed (estate \(handle.estateUUID, privacy: .public)): \(reason, privacy: .public)")
            case .held(let lease):
                do {
                    total += try await queue.reclaimInFlight(stream: kind.streamID)
                } catch {
                    Self.dreamLog.error(
                        "duty \(kind.rawValue, privacy: .public) reclaim failed (estate \(handle.estateUUID, privacy: .public)): \(String(describing: error), privacy: .public)")
                }
                lease.release()
            }
        }
        if total > 0 {
            Self.dreamLog.info(
                "reclaimed \(total) orphaned duty job(s) for estate \(handle.estateUUID, privacy: .public)")
        }
        return total
    }
}
