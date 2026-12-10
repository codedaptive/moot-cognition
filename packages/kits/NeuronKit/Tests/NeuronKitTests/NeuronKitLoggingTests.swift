// NeuronKitLoggingTests.swift
//
// Pins the default OSLog subsystem NeuronKit's loggers write under.
// kit, and a host that sets nothing must get it.

import Testing
@testable import NeuronKit

/// The default OSLog subsystem for NeuronKit's loggers.
///
/// the category set to the module name. This suite reads the declared
/// default that a host gets when it sets nothing. No other test in this target
/// references `NeuronKitLogging`, so nothing changes the value before the read.
@Suite("NeuronKitLogging default subsystem")
struct NeuronKitLoggingTests {

    /// A host that sets nothing gets the fleet subsystem "com.mootx01.kit".
    @Test("default OSLog subsystem is com.mootx01.kit")
    func defaultSubsystemIsFleetSubsystem() {
        #expect(NeuronKitLogging.subsystem == "com.mootx01.kit",
                "CLAUDE.md fleet subsystem for Swift OSLog")
    }
}
