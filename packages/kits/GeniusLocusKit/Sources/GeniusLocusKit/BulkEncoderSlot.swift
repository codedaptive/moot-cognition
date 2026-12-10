// BulkEncoderSlot.swift — GeniusLocusKit

import CorpusKit
import FactExtractionKit
import Foundation


/// What an estate holds for a bulk-lane encoder (span encoder or cross
/// encoder) while the two compute units differ: a load in flight, which a
/// second bulk request awaits so one program is loaded, or the encoder.
enum BulkEncoderSlot<Encoder: Sendable>: Sendable {
    /// The load, started on the first bulk request.
    case loading(Task<Encoder?, Never>)
    /// The loaded encoder.
    case loaded(Encoder)
}
