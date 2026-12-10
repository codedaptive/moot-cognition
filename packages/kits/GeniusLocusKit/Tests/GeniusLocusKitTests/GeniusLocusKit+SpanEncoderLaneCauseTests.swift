import Testing
import CorpusKit
@testable import GeniusLocusKit

@Suite struct SpanEncoderLaneCauseTests {
    @Test func causeStrings() {
        #expect(GeniusLocusKit.spanEncoderLaneCause(step: "load", .deadlineExceeded("x")) == "load deadline exceeded (x)")
        #expect(GeniusLocusKit.spanEncoderLaneCause(step: "encode", .modelDead("x")) == "encode model dead (x)")
        #expect(GeniusLocusKit.spanEncoderLaneCause(step: "load", .loadFailed("x")) == "load failed (loadFailed(\"x\"))")
    }
}
