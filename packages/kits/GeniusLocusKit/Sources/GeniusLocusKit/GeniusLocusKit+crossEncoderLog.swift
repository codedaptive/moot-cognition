// GeniusLocusKit+crossEncoderLog.swift — GeniusLocusKit
//
// The cross encoder lifecycle's logger (lifecycle overview: CrossEncoderLifecycle.swift).

import Foundation
import CorpusKit
import CorpusKitProviders
import LocusKit
import MootProductIdentity
import OSLog

extension GeniusLocusKit {

    static var crossEncoderLog: Logger {
        Logger(subsystem: MootProductIdentity.Logging.subsystem, category: "GeniusLocusKit")
    }
}
