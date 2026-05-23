import Foundation

public actor ClaudeAgentRuntime: AgentRuntime {

    public nonisolated var provider: AgentProvider {
        .claudeCode
    }

    public let configuration: ClaudeRuntimeConfiguration
    public private(set) var sessionID: String?

    private let runner: RuntimeProcessRunner
    private let parser: ClaudeRuntimeEventParser

    public init(configuration: ClaudeRuntimeConfiguration = ClaudeRuntimeConfiguration(), resumeSessionID: String? = nil) {
        self.configuration = configuration
        self.sessionID = resumeSessionID
        self.runner = RuntimeProcessRunner()
        self.parser = ClaudeRuntimeEventParser()
    }

    public func run(_ request: AgentTurnRequest) async -> AsyncThrowingStream<AgentTurnEvent, Error> {
        let configuration = configuration
        let resumeSessionID = sessionID
        let command = configuration.shellCommand(resumeSessionID: resumeSessionID)
        let workingDirectory = request.workingDirectory ?? configuration.workingDirectory
        let environment = configuration.environment
        let outputFormat = configuration.outputFormat
        let parser = parser
        let runner = runner

        return AsyncThrowingStream { continuation in
            let task = Task {
                var mapper = ClaudeAgentEventMapper()
                var textOutput: [String] = []
                do {
                    let lines = await runner.lines(
                        executablePath: configuration.shellPath,
                        arguments: ["-lic", command],
                        standardInput: request.prompt,
                        workingDirectory: workingDirectory,
                        environment: environment
                    )
                    for try await line in lines {
                        if outputFormat == .text {
                            switch line.stream {
                            case .standardOutput:
                                textOutput.append(line.text)
                                continuation.yield(.assistantDelta(line.text))
                            case .standardError:
                                continuation.yield(.activity(AgentRuntimeActivity(
                                    title: line.stream.rawValue,
                                    detail: line.text
                                )))
                            }
                        } else {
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
                    }
                    if outputFormat == .text {
                        let finalMessage = textOutput.joined(separator: "\n")
                        if !finalMessage.isEmpty {
                            continuation.yield(.assistantMessage(finalMessage))
                        }
                        continuation.yield(.completed(AgentTurnResult(
                            sessionID: resumeSessionID,
                            finalMessage: finalMessage
                        )))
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
            sessionID = session.sessionID
        } else if case .completed(let result) = event,
                  let resultSessionID = result.sessionID,
                  !resultSessionID.isEmpty {
            sessionID = resultSessionID
        }
    }
}
