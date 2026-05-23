@_exported import AgentMesh
import Foundation

public protocol AgentTurnEventMapping: Sendable {
    associatedtype SourceEvent: Sendable

    mutating func map(_ event: SourceEvent) -> [AgentTurnEvent]
}

public struct AgentTurnEventStream<Mapper: AgentTurnEventMapping>: Sendable {

    public var mapper: Mapper

    public init(mapper: Mapper) {
        self.mapper = mapper
    }

    public func events(
        from source: AsyncThrowingStream<Mapper.SourceEvent, Error>
    ) -> AsyncThrowingStream<AgentTurnEvent, Error> {
        let initialMapper = mapper
        return AsyncThrowingStream { continuation in
            let task = Task {
                var mapper = initialMapper
                do {
                    for try await sourceEvent in source {
                        for event in mapper.map(sourceEvent) {
                            continuation.yield(event)
                            if case .failed(let failure) = event {
                                continuation.finish(throwing: failure)
                                return
                            }
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
}

public struct AgentTurnAccumulator: Sendable, Hashable {

    public private(set) var latestMessage: String
    public private(set) var result: AgentTurnResult?
    public private(set) var failure: AgentTurnFailure?

    public init() {
        self.latestMessage = ""
        self.result = nil
        self.failure = nil
    }

    public mutating func consume(_ event: AgentTurnEvent) {
        switch event {
        case .sessionStarted, .activity, .interactionRequested:
            break
        case .assistantDelta(let delta):
            latestMessage += delta
        case .assistantMessage(let message):
            latestMessage = message
        case .completed(let result):
            self.result = result
            if !result.finalMessage.isEmpty {
                latestMessage = result.finalMessage
            }
        case .failed(let failure):
            self.failure = failure
        }
    }
}
