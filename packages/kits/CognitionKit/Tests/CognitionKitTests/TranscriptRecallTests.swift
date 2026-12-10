import Testing
import GeniusLocusKit
import LocusKit
@testable import CognitionKit

@Suite("TranscriptRecall")
struct TranscriptRecallTests {
    @Test("strict transcript recall with no active rerank source exposes no generic matches")
    func unavailableDoesNotReturnFusedMatches() async throws {
        let reads = RecipeEstateReadsFake()
        let handle = makeTestHandle()
        let drawer = makeTestDrawer(content: "speaker: bring the file to tomorrow's review")
        let outcome = StrictTranscriptRerankOutcome(
            status: .unavailable, reason: .activeEncoderUnavailable,
            encoderModelID: nil, encoderModelVersion: nil, queryDimension: nil,
            freshHeadCandidates: 0, scoredHeadCandidates: 0)
        let report = CrossEncoderReport(
            status: .degraded, requested: true, reason: "activeEncoderUnavailable",
            profileID: "transcript_strict", modelVersion: nil, backend: nil,
            pool: 0, head: 0, spans: 0, scored: 0, coldLoad: false, stageMillis: nil,
            strictTranscript: outcome)
        await reads.scriptRecallRequest { _, request in
            guard request.queryText == "file review", request.rerankDirective != nil else {
                throw FakeUnscripted(verb: "recall(request)")
            }
            return makeRecallResult(request: request, hits: [makeRecallHit(drawer)], crossEncoder: report)
        }

        let output = try await TranscriptRecall().run(
            input: .init(query: "file review", filter: .currentlyBelieve), estate: handle, reads: reads)
        #expect(output.outcome.status == .unavailable)
        #expect(output.matches.isEmpty)
    }
}
