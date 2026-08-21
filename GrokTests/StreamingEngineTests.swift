import Foundation
import Testing
@testable import Grok

@Suite(.serialized)
struct StreamingEngineTests {
    @Test func textFixtureEmitsDeltasAndCompleted() throws {
        let events = StreamingEngine.events(from: try fixture("sse_text.txt"))
        #expect(events == [
            .textDelta("Hello"),
            .textDelta(" world"),
            .completed,
        ])
    }

    @Test func reasoningSearchFixtureEmitsChipsCitationsAndEncrypted() throws {
        let events = StreamingEngine.events(from: try fixture("sse_reasoning_search.txt"))
        #expect(events == [
            .reasoningDelta("thinking"),
            .searchStarted(kind: "web"),
            .searchStarted(kind: "x"),
            .citations(["https://example.com/doc"]),
            .encryptedReasoning(Data("enc-blob".utf8)),
            .textDelta("answer"),
            .completed,
        ])
    }

    @Test func unknownEventsAreIgnored() throws {
        let events = StreamingEngine.events(from: try fixture("sse_unknown_event.txt"))
        #expect(events == [
            .textDelta("ok"),
            .completed,
        ])
    }

    @Test func reasoningDeltaAliasAndSourcesCitationsAndError() {
        let sse = """
        data: {"type":"response.reasoning.delta","delta":"hmm"}

        data: {"type":"response.web_search_call.added"}

        data: {"type":"web_search_call.action.sources","sources":[{"url":"https://a.example"},{"url":"https://b.example"}]}

        data: {"type":"error","message":"boom"}

        """
        let events = StreamingEngine.events(from: Data(sse.utf8))
        #expect(events == [
            .reasoningDelta("hmm"),
            .searchStarted(kind: "web"),
            .citations(["https://a.example", "https://b.example"]),
            .error("boom"),
        ])
    }

    @Test func consumeBuffersIncompleteFramesAcrossOneByteChunks() async throws {
        let blob = try fixture("sse_text.txt")
        let chunks = blob.map { Data([$0]) }
        let collected = try await collect(StreamingEngine.consume(DataChunks(chunks: chunks)))
        #expect(collected == StreamingEngine.events(from: blob))
    }

    @Test func consumeSurfacesThrownSequenceError() async {
        await #expect(throws: ProbeError.boom) {
            let stream = StreamingEngine.consume(
                ThrowingChunks(
                    chunks: [Data("data: {\"type\":\"response.output_text.delta\",\"delta\":\"x\"}".utf8)],
                    error: ProbeError.boom
                )
            )
            for try await _ in stream {}
        }
    }

    @Test func consumeCancelStopsDelivery() async throws {
        let blob = try fixture("sse_text.txt")
        let stream = StreamingEngine.consume(DataChunks(chunks: blob.map { Data([$0]) }))
        var count = 0
        for try await _ in stream {
            count += 1
            break
        }
        #expect(count == 1)
    }

    @Test func functionCallItemIsParsed() {
        let sse = """
        data: {"type":"response.output_item.added","item":{"type":"function_call","name":"hubspot__search","call_id":"c1","arguments":"{\\"q\\":\\"acme\\"}"}}

        data: {"type":"response.completed"}

        """
        let events = StreamingEngine.events(from: Data(sse.utf8))
        #expect(events.contains(.functionCall(name: "hubspot__search", callId: "c1", arguments: #"{"q":"acme"}"#)))
        #expect(events.contains(.completed))
    }
}

private enum ProbeError: Error { case boom }

private final class FixtureAnchor: NSObject {}

private func fixture(_ name: String) throws -> Data {
    let bundle = Bundle(for: FixtureAnchor.self)
    let resource = (name as NSString).deletingPathExtension
    let ext = (name as NSString).pathExtension
    if let url = bundle.url(forResource: resource, withExtension: ext) {
        return try Data(contentsOf: url)
    }
    let fallback = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures")
        .appendingPathComponent(name)
    return try Data(contentsOf: fallback)
}

private func collect(_ stream: AsyncThrowingStream<StreamEvent, Error>) async throws -> [StreamEvent] {
    var events: [StreamEvent] = []
    for try await event in stream {
        events.append(event)
    }
    return events
}

private struct DataChunks: AsyncSequence, Sendable {
    typealias Element = Data
    let chunks: [Data]
    struct AsyncIterator: AsyncIteratorProtocol, Sendable {
        let chunks: [Data]
        var index = 0
        mutating func next() -> Data? {
            guard index < chunks.count else { return nil }
            defer { index += 1 }
            return chunks[index]
        }
    }
    func makeAsyncIterator() -> AsyncIterator {
        AsyncIterator(chunks: chunks)
    }
}

private struct ThrowingChunks: AsyncSequence, Sendable {
    typealias Element = Data
    let chunks: [Data]
    let error: ProbeError
    struct AsyncIterator: AsyncIteratorProtocol, Sendable {
        let chunks: [Data]
        let error: ProbeError
        var index = 0
        mutating func next() throws -> Data? {
            if index < chunks.count {
                defer { index += 1 }
                return chunks[index]
            }
            throw error
        }
    }
    func makeAsyncIterator() -> AsyncIterator {
        AsyncIterator(chunks: chunks, error: error)
    }
}
