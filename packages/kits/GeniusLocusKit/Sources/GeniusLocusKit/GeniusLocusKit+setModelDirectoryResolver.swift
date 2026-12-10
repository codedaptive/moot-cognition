// GeniusLocusKit+setModelDirectoryResolver.swift
//
// Installs the model-directory resolver (encoder activation: GeniusLocusKit+EncoderActivation.swift).

import Foundation
import MootProductIdentity
import OSLog
import CorpusKit
import LocusKit
import CorpusKitProviders

public extension GeniusLocusKit {

    /// Install the model-directory resolver used by every later activation.
    /// The bundling unit calls this once at daemon start; tests inject a
    /// scratch-directory resolver.
    func setModelDirectoryResolver(_ resolver: any ModelDirectoryResolving) {
        modelDirectoryResolver = resolver
    }
}
