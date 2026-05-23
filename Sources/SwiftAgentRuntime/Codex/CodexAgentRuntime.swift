import Foundation

public actor CodexAgentRuntime: AgentRuntime {

    public nonisolated var provider: AgentProvider {
        .codex
    }

    public let configuration: CodexRuntimeConfiguration
    public private(set) var threadID: String?

    private let runner: RuntimeProcessRunner
    private let parser: CodexRuntimeEventParser

    public init(configuration: CodexRuntimeConfiguration = CodexRuntimeConfiguration(), resumeThreadID: String? = nil) {
        self.configuration = configuration
        self.threadID = resumeThreadID
        self.runner = RuntimeProcessRunner()
        self.parser = CodexRuntimeEventParser()
    }

    public func run(_ request: AgentTurnRequest) async -> AsyncThrowingStream<AgentTurnEvent, Error> {
        let configuration = configuration
        let resumeThreadID = threadID
        let arguments = configuration.arguments(resumeThreadID: resumeThreadID)
        let executablePath = configuration.executablePath
        let workingDirectory = request.workingDirectory ?? configuration.workingDirectory
        let environment = configuration.environment
        let parser = parser
        let runner = runner

        return AsyncThrowingStream { continuation in
            let task = Task {
                var mapper = CodexAgentEventMapper()
                do {
                    let lines = await runner.lines(
                        executablePath: executablePath,
                        arguments: arguments,
                        standardInput: request.prompt,
                        workingDirectory: workingDirectory,
                        environment: environment
                    )
                    for try await line in lines {
                        let runtimeEvent = parser.parse(line)
                        for event in mapper.map(runtimeEvent) {
                            self.updateSession(from: event)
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

    public func cancel() async {
        await runner.cancel()
    }

    public func respond(to response: AgentInteractionResponse) async throws {
        throw AgentInteractionResponseError.unsupported(provider)
    }

    private func updateSession(from event: AgentTurnEvent) {
        if case .sessionStarted(let session) = event {
            threadID = session.sessionID
        }
    }
}
