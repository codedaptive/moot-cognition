import Foundation
import MootProductIdentity
import OSLog
import SubstrateTypes
import PersistenceKit
import PersistenceKitInMemory
import QueueKit
import LocusKit

/// Routing surface the scheduler calls back into. Implemented for
/// `GeniusLocusKit` by `SchedulerDispatcher` (SchedulerDispatcher.swift). The indirection keeps the
/// scheduler unit-testable against a mock dispatcher and keeps the
/// dependency direction "scheduler → GLK actor" through a value
/// instead of a back-reference, which lets the scheduler exist as a
/// standalone actor.
public protocol SignalDispatcher: Sendable {
    func dispatchPropose(handle: EstateHandle, frame: ProposeFrame) async throws
    func dispatchAssociate(handle: EstateHandle, frame: AssociateFrame) async throws
}
