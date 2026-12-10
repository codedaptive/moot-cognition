
import Foundation
import LocusKit
import SubstrateTypes

extension GeniusLocusKit {

    /// A batch of `kind` ran on `handle`: its next count is taken fresh.
    func dutyBatchRan(_ kind: DutyKind, in handle: EstateHandle) {
        dutyCensusByHandle[handle, default: DutyCensus()].dirty.insert(kind)
    }

    /// A full batch of `kind` paid `units` on `handle` and more is owed: the
    /// cached count drops by `units` instead of being taken again. Taken
    /// fresh instead when the kind is already dirty, has no count, or the
    /// drop would reach zero, so the drain never stops on a count it
    /// subtracted down rather than measured.
    func dutyBatchPaid(_ kind: DutyKind, units: Int, in handle: EstateHandle) {
        var census = dutyCensusByHandle[handle] ?? DutyCensus()
        if !census.dirty.contains(kind), let count = census.counts[kind], count > units {
            census.counts[kind] = count - units
        } else {
            census.dirty.insert(kind)
        }
        dutyCensusByHandle[handle] = census
    }
}
