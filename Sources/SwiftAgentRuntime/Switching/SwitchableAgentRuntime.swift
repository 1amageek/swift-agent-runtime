import Foundation

public enum AgentRuntimeSelection: Sendable, Hashable {
    case codex
    case claudeCode
}

public actor SwitchableAgentRuntime {

    public private(set) var selection: AgentRuntimeSelection

    private let codex: CodexAgentRuntime
    private let claude: ClaudeAgentRuntime
    private var activeRuns: [UUID: AgentRuntimeSelection]
    private var lastActiveRunID: UUID?

    public init(
        selection: AgentRuntimeSelection = .codex,
        codex: CodexAgentRuntime = CodexAgentRuntime(),
        claude: ClaudeAgentRuntime = ClaudeAgentRuntime()
    ) {
        self.selection = selection
        self.codex = codex
        self.claude = claude
        self.activeRuns = [:]
        self.lastActiveRunID = nil
    }

    public func use(_ selection: AgentRuntimeSelection) {
        self.selection = selection
    }

    public func runtime(for selection: AgentRuntimeSelection) -> any AgentRuntime {
        switch selection {
        case .codex:
            return codex
        case .claudeCode:
            return claude
        }
    }

    public func run(_ request: AgentTurnRequest) async -> AsyncThrowingStream<AgentTurnEvent, Error> {
        await run(request, using: selection)
    }

    public func run(
        _ request: AgentTurnRequest,
        using selection: AgentRuntimeSelection
    ) async -> AsyncThrowingStream<AgentTurnEvent, Error> {
        let runtime = runtime(for: selection)
        let runID = UUID()
        activeRuns[runID] = selection
        lastActiveRunID = runID
        let stream = await runtime.run(request)

        return AsyncThrowingStream { continuation in
            let task = Task {
                defer {
                    Task {
                        await self.unregisterActiveRun(runID)
                    }
                }
                do {
                    for try await event in stream {
                        continuation.yield(event)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
                Task {
                    await runtime.cancel()
                    await self.unregisterActiveRun(runID)
                }
            }
        }
    }

    public func cancelCurrent() async {
        let target = activeSelectionForCancellation() ?? selection
        await runtime(for: target).cancel()
    }

    public func respond(to response: AgentInteractionResponse) async throws {
        let target = activeSelectionForCancellation() ?? selection
        try await runtime(for: target).respond(to: response)
    }

    private func activeSelectionForCancellation() -> AgentRuntimeSelection? {
        if activeRuns.values.contains(selection) {
            return selection
        }
        guard let lastActiveRunID else {
            return nil
        }
        return activeRuns[lastActiveRunID]
    }

    private func unregisterActiveRun(_ runID: UUID) async {
        activeRuns.removeValue(forKey: runID)
        if lastActiveRunID == runID {
            lastActiveRunID = activeRuns.keys.first
        }
    }
}
