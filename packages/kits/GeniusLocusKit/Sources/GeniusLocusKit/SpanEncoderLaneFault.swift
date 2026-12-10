// SpanEncoderLaneFault.swift
//
// Which span-encoder errors end the encoder lane for the rest of an open.
// CorpusKit's contract (EncoderError, CORPUSKIT_SPEC 12.2): a call that
// overran its bound (`deadlineExceeded`) left a Core AI call running that
// cannot be cancelled, and a model marked dead (`modelDead`) stays dead. A
// load overrun is never retried, and nothing loads again beside a stuck
// call, so either error turns the lane off until the estate reopens.

import CorpusKit

/// Classifies span-encoder errors for the encoder lane.
enum SpanEncoderLaneFault {
    /// True exactly for `EncoderError.deadlineExceeded` and
    /// `EncoderError.modelDead`, decided by the case, never the text.
    static func isLaneFatal(_ error: any Error) -> Bool {
        switch error as? EncoderError {
        case .deadlineExceeded?, .modelDead?: true
        default: false
        }
    }
}
