// Swift only: the Rust fact-vector passes have no cancellation; Rust marks per page in fact_vector_pass_steps.rs `encode_owed_fact_vector_page`.
import CorpusKit
import Foundation
import GeniusLocusKitTestSupport
import Testing
@testable import GeniusLocusKit

/// Encodes every call; from its second call on it cancels the task it runs
/// in, so the page that call serves writes nothing and the pass throws at
/// the next page's cancellation check.
private actor CancelOnSecondPageEncoder: SpanEncoder {
    nonisolated let spec: EncoderModelSpec = .floor
    private var calls = 0

    func encodeQuery(_ text: String) async throws -> [Float] { [0.25, 0.75] }

    func encodeSpans(_ spans: [String]) async throws -> [[Float]] {
        calls += 1
        if calls > 1 { withUnsafeCurrentTask { $0?.cancel() } }
        return spans.map { _ in [0.5, 0.5] }
    }
}

@Suite struct FactVectorPassCensusTests {
    @Test func anInterruptedFactPassLeavesSpanEncodeDirty() async throws {
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let (kit, handle, estate, _) = try await makeKit(owner: "interrupted-fact-pass")
        // Filed with no encoder registered: each fact owes its vectors.
        for subject in ["owed fact one", "owed fact two", "owed fact three"] {
            _ = try await addKGFact(kit, handle, subject: subject)
        }
        await kit.setTestEncoderBatchRead { _ in 1 }
        await kit.registerSpanEncoder(CancelOnSecondPageEncoder(), for: handle)
        // The span-encode duty counts only on an estate provisioned for the
        // encoder with a vector store (its prerequisites; `makeKit` registers
        // the store); without them `dutyDebt` answers 0 and
        // leaves the mark the registration set. A fresh count then leaves the
        // span-encode census clean before the pass.
        try await kit.provisionEmbeddingProvider(GeniusLocusKit.encoderProviderID, for: handle)
        _ = try await kit.dutyDebt(.spanEncode, in: handle, now: now)
        #expect(await kit.dutyCensusByHandle[handle]?.dirty.contains(.spanEncode) != true)

        await #expect(throws: CancellationError.self) {
            _ = try await Task { try await kit.encodeOwedFactVectors(handle, now: now) }.value
        }

        #expect(try await estate.countFactVectorDebt() == 2, "the first page wrote, the rest stayed owed")
        #expect(await kit.dutyCensusByHandle[handle]?.dirty.contains(.spanEncode) == true)
        try await kit.close(handle)
    }
}
