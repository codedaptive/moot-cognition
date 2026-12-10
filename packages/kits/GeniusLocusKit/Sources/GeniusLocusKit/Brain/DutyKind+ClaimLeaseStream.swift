
import QueueKit

extension DutyKind {
    var claimLeaseStream: StreamID { StreamID(rawValue: "duty-claim-" + rawValue) }
}
