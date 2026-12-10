// GeniusLocusKit+encoderLog.swift
//
// The encoder lanes' logger (encoder activation: GeniusLocusKit+EncoderActivation.swift).

import Foundation
import MootProductIdentity
import OSLog
import CorpusKit
import LocusKit
import CorpusKitProviders

public extension GeniusLocusKit {

    /// Internal: the activation and bulk-lane files log on it too.
    internal static var encoderLog: Logger {
        Logger(subsystem: MootProductIdentity.Logging.subsystem, category: "GeniusLocusKit")
    }
}
