import SwiftAgentRuntime
import Testing

@Suite("SwitchableAgentRuntime", .serialized)
struct SwitchableAgentRuntimeTests {

    @Test("returns provider-specific runtimes and switches selection")
    func switchesSelection() async {
        let runtime = SwitchableAgentRuntime()

        let codex = await runtime.runtime(for: .codex)
        let claude = await runtime.runtime(for: .claudeCode)
        #expect(codex.provider == .codex)
        #expect(claude.provider == .claudeCode)

        await runtime.use(.claudeCode)
        let selection = await runtime.selection
        #expect(selection == .claudeCode)
    }

    @Test("runs Codex and Claude through the same switchable runtime")
    func runsBothBackends() async throws {
        let folder = try TemporaryRuntimeDirectory()
        defer {
            folder.cleanup()
        }
        let codexExecutable = try folder.writeExecutable(name: "fake-codex", contents: """
        #!/bin/sh
        cat >/dev/null
        echo '{"type":"thread.started","thread_id":"thread-1"}'
        echo '{"type":"item.completed","item":{"type":"agent_message","text":"Codex"}}'
        echo '{"type":"turn.completed"}'
        """)
        let claudeExecutable = try folder.writeExecutable(name: "fake-claude", contents: """
        #!/bin/sh
        cat >/dev/null
        echo '{"type":"system","session_id":"session-1"}'
        echo '{"type":"assistant","session_id":"session-1","message":{"content":[{"type":"text","text":"Claude"}]}}'
        echo '{"type":"result","session_id":"session-1","result":"","is_error":false}'
        """)
        let runtime = SwitchableAgentRuntime(
            selection: .codex,
            codex: CodexAgentRuntime(configuration: CodexRuntimeConfiguration(
                executablePath: codexExecutable.path,
                model: nil
            )),
            claude: ClaudeAgentRuntime(configuration: ClaudeRuntimeConfiguration(
                executablePath: claudeExecutable.path,
                model: nil,
                shellPath: "/bin/sh"
            ))
        )

        let codexEvents = try await collectEvents(from: await runtime.run(AgentTurnRequest(prompt: "codex")))
        await runtime.use(.claudeCode)
        let claudeEvents = try await collectEvents(from: await runtime.run(AgentTurnRequest(prompt: "claude")))

        #expect(codexEvents.contains(.assistantMessage("Codex")))
        #expect(claudeEvents.contains(.assistantMessage("Claude")))
    }

    @Test("cancelCurrent targets the in-flight runtime after selection changes")
    func cancelCurrentUsesInFlightRuntime() async throws {
        let folder = try TemporaryRuntimeDirectory()
        defer {
            folder.cleanup()
        }
        let terminated = folder.file("codex-terminated")
        let codexExecutable = try folder.writeExecutable(name: "fake-codex", contents: """
        #!/bin/sh
        trap 'echo terminated > "$RUNTIME_TERMINATED_FILE"; exit 0' TERM
        cat >/dev/null
        echo '{"type":"thread.started","thread_id":"thread-1"}'
        while true; do sleep 1; done
        """)
        let claudeExecutable = try folder.writeExecutable(name: "fake-claude", contents: """
        #!/bin/sh
        cat >/dev/null
        echo '{"type":"result","session_id":"session-1","result":"Claude","is_error":false}'
        """)
        let runtime = SwitchableAgentRuntime(
            selection: .codex,
            codex: CodexAgentRuntime(configuration: CodexRuntimeConfiguration(
                executablePath: codexExecutable.path,
                model: nil,
                environment: ["RUNTIME_TERMINATED_FILE": terminated.path]
            )),
            claude: ClaudeAgentRuntime(configuration: ClaudeRuntimeConfiguration(
                executablePath: claudeExecutable.path,
                model: nil,
                shellPath: "/bin/sh"
            ))
        )
        let stream = await runtime.run(AgentTurnRequest(prompt: "hang"))
        var iterator = stream.makeAsyncIterator()
        let firstEvent = try await iterator.next()
        #expect(firstEvent == .sessionStarted(AgentRuntimeSession(provider: .codex, sessionID: "thread-1")))

        await runtime.use(.claudeCode)
        await runtime.cancelCurrent()

        #expect(await waitForFile(terminated))
        await drainCancelledStream(&iterator)
    }

    @Test("respond targets the in-flight runtime after selection changes")
    func respondUsesInFlightRuntime() async throws {
        let folder = try TemporaryRuntimeDirectory()
        defer {
            folder.cleanup()
        }
        let codexExecutable = try folder.writeExecutable(name: "fake-codex", contents: """
        #!/bin/sh
        cat >/dev/null
        echo '{"type":"thread.started","thread_id":"thread-1"}'
        while true; do sleep 1; done
        """)
        let claudeExecutable = try folder.writeExecutable(name: "fake-claude", contents: """
        #!/bin/sh
        cat >/dev/null
        echo '{"type":"result","session_id":"session-1","result":"Claude","is_error":false}'
        """)
        let runtime = SwitchableAgentRuntime(
            selection: .codex,
            codex: CodexAgentRuntime(configuration: CodexRuntimeConfiguration(
                executablePath: codexExecutable.path,
                model: nil
            )),
            claude: ClaudeAgentRuntime(configuration: ClaudeRuntimeConfiguration(
                executablePath: claudeExecutable.path,
                model: nil,
                shellPath: "/bin/sh"
            ))
        )
        let stream = await runtime.run(AgentTurnRequest(prompt: "hang"))
        var iterator = stream.makeAsyncIterator()
        let firstEvent = try await iterator.next()
        #expect(firstEvent == .sessionStarted(AgentRuntimeSession(provider: .codex, sessionID: "thread-1")))

        await runtime.use(.claudeCode)

        do {
            try await runtime.respond(to: AgentInteractionResponse(requestID: "request-1", optionID: "allow_once"))
            Issue.record("expected codex unsupported response")
        } catch let error as AgentInteractionResponseError {
            #expect(error == .unsupported(.codex))
        }

        await runtime.cancelCurrent()
        await drainCancelledStream(&iterator)
    }
}
