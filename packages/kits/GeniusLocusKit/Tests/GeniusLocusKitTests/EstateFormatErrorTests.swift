// EstateFormatErrorTests.swift
//
// Pins the text of `EstateFormatError.migrationRequired(current:)`. The line is
// shared with rust-migrations' `MigrationChainError::MigrationRequired`, and
// `GLKMigrationCatalogError.migrationRequired` carries the same line, so an
// unstamped estate reads the same refusal from either port.

import Testing
import GeniusLocusKit

@Suite("EstateFormatErrorTests")
struct EstateFormatErrorTests {
    @Test("migrationRequired reads the line rust-migrations' MigrationChainError::MigrationRequired prints")
    func migrationRequiredDescription() {
        #expect(
            EstateFormatError.migrationRequired(current: .current).description
                == "estate is initialized but carries no format stamp; run mootx01 upgrade with the estate stopped"
        )
    }
}
