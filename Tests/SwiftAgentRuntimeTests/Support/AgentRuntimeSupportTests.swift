import SwiftAgentRuntime
import Testing

@Suite("Agent runtime support")
struct AgentRuntimeSupportTests {

    @Test("stream mapper forwards events and stops on failure")
    func streamMapperStopsOnFailure() async throws {
        let source = AsyncThrowingStream<TestSourceEvent, Error> { continuation in
            continuation.yield(.text("hello"))
            continuation.yield(.fail("nope"))
            continuation.yield(.text("ignored"))
            continuation.finish()
        }
        let stream = AgentTurnEventStream(mapper: TestMapper()).events(from: source)
        var events: [AgentTurnEvent] = []

        do {
            for try await event in stream {
                events.append(event)
            }
            Issue.record("expected failure")
        } catch let failure as AgentTurnFailure {
            #expect(failure.message == "nope")
        }

        #expect(events == [
            .assistantMessage("hello"),
            .failed(AgentTurnFailure("nope")),
        ])
    }

    @Test("accumulator separates deltas final message and result")
    func accumulator() {
        var accumulator = AgentTurnAccumulator()

        accumulator.consume(.assistantDelta("Hel"))
        accumulator.consume(.assistantDelta("lo"))
        #expect(accumulator.latestMessage == "Hello")

        accumulator.consume(.assistantMessage("Final"))
        #expect(accumulator.latestMessage == "Final")

        accumulator.consume(.completed(AgentTurnResult(sessionID: "s1", finalMessage: "")))
        #expect(accumulator.latestMessage == "Final")

        accumulator.consume(.completed(AgentTurnResult(sessionID: "s1", finalMessage: "Done")))
        #expect(accumulator.latestMessage == "Done")
    }
}

private enum TestSourceEvent: Sendable {
    case text(String)
    case fail(String)
}

private struct TestMapper: AgentTurnEventMapping {

    mutating func map(_ event: TestSourceEvent) -> [AgentTurnEvent] {
        switch event {
        case .text(let text):
            return [.assistantMessage(text)]
        case .fail(let message):
            return [.failed(AgentTurnFailure(message))]
        }
    }
}
