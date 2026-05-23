import Foundation
import SwiftAgentRuntime
import Testing

@Suite("Claude runtime", .serialized)
struct ClaudeRuntimeTests {

    @Test("configuration emits help documented print flags")
    func arguments() {
        let configuration = ClaudeRuntimeConfiguration(
            executablePath: "/opt/homebrew/bin/claude",
            model: "sonnet",
            fallbackModel: "opus",
            agent: "reviewer",
            allowedTools: ["Bash(git *)"],
            disallowedTools: ["WebFetch"],
            tools: ["Read", "Edit"],
            effort: .xhigh,
            includeHookEvents: true,
            jsonSchema: #"{"type":"object"}"#,
            maxBudgetUSD: "1.25",
            pluginURLs: ["https://example.com/plugin.zip"],
            remoteControl: .value("control"),
            settingSources: ["user", "project"],
            settings: "/tmp/settings.json",
            tmux: .flag,
            worktree: .value("feature")
        )

        let args = configuration.arguments(prompt: "hello", resumeSessionID: "session-1")

        #expect(args.contains("-p"))
        #expect(args.contains("hello"))
        #expect(args.contains("--output-format"))
        #expect(args.contains("stream-json"))
        #expect(args.contains("--model"))
        #expect(args.contains("sonnet"))
        #expect(args.contains("--fallback-model"))
        #expect(args.contains("opus"))
        #expect(args.contains("--resume"))
        #expect(args.contains("session-1"))
        #expect(args.contains("--agent"))
        #expect(args.contains("reviewer"))
        #expect(args.contains("--tools"))
        #expect(args.contains("Read"))
        #expect(args.contains("Edit"))
        #expect(args.contains("--allowedTools"))
        #expect(args.contains("Bash(git *)"))
        #expect(args.contains("--disallowedTools"))
        #expect(args.contains("WebFetch"))
        #expect(args.contains("--effort"))
        #expect(args.contains("xhigh"))
        #expect(args.contains("--include-hook-events"))
        #expect(args.contains("--json-schema"))
        #expect(args.contains(#"{"type":"object"}"#))
        #expect(args.contains("--max-budget-usd"))
        #expect(args.contains("1.25"))
        #expect(args.contains("--plugin-url"))
        #expect(args.contains("https://example.com/plugin.zip"))
        #expect(args.contains("--remote-control"))
        #expect(args.contains("control"))
        #expect(args.contains("--setting-sources"))
        #expect(args.contains("user,project"))
        #expect(args.contains("--settings"))
        #expect(args.contains("/tmp/settings.json"))
        #expect(args.contains("--tmux"))
        #expect(args.contains("--worktree"))
        #expect(args.contains("feature"))
    }

    @Test("parser and mapper separate deltas final message and result")
    func parserAndMapper() {
        let parser = ClaudeRuntimeEventParser()
        var mapper = ClaudeAgentEventMapper()
        let lines = [
            RuntimeOutputLine(stream: .standardOutput, text: #"{"type":"system","session_id":"session-1"}"#),
            RuntimeOutputLine(stream: .standardOutput, text: #"{"type":"stream_event","session_id":"session-1","event":{"type":"content_block_delta","delta":{"text":"Hel"}}}"#),
            RuntimeOutputLine(stream: .standardOutput, text: #"{"type":"stream_event","session_id":"session-1","event":{"type":"content_block_delta","delta":{"text":"lo"}}}"#),
            RuntimeOutputLine(stream: .standardOutput, text: #"{"type":"assistant","session_id":"session-1","message":{"content":[{"type":"text","text":"Hello"}]}}"#),
            RuntimeOutputLine(stream: .standardOutput, text: #"{"type":"result","session_id":"session-1","result":"","is_error":false,"usage":{"input_tokens":1,"cache_read_input_tokens":2,"output_tokens":3}}"#),
        ]
        let events = lines.flatMap { mapper.map(parser.parse($0)) }

        #expect(events[0] == .sessionStarted(AgentRuntimeSession(provider: .claudeCode, sessionID: "session-1")))
        #expect(events[1] == .assistantDelta("Hel"))
        #expect(events[2] == .assistantDelta("lo"))
        #expect(events[3] == .assistantMessage("Hello"))
        guard case .completed(let result) = events[4] else {
            Issue.record("expected completion")
            return
        }
        #expect(result.finalMessage == "Hello")
        #expect(result.usage?.cachedInputTokens == 2)
    }

    @Test("result errors become failures")
    func resultError() {
        let parser = ClaudeRuntimeEventParser()
        var mapper = ClaudeAgentEventMapper()
        let event = parser.parse(RuntimeOutputLine(
            stream: .standardOutput,
            text: #"{"type":"result","session_id":"session-1","result":"tool failed","is_error":true}"#
        ))

        #expect(mapper.map(event) == [.failed(AgentTurnFailure("tool failed"))])
    }

    @Test("parser maps json output result without type")
    func jsonResultWithoutType() {
        let parser = ClaudeRuntimeEventParser()
        var mapper = ClaudeAgentEventMapper()
        let event = parser.parse(RuntimeOutputLine(
            stream: .standardOutput,
            text: #"{"session_id":"session-1","result":"JSON done","is_error":false}"#
        ))
        let events = mapper.map(event)

        guard case .completed(let result) = events.first else {
            Issue.record("expected completion")
            return
        }
        #expect(result.sessionID == "session-1")
        #expect(result.finalMessage == "JSON done")
    }

    @Test("runtime maps text output to a completion")
    func runtimeMapsTextOutput() async throws {
        let folder = try TemporaryRuntimeDirectory()
        defer {
            folder.cleanup()
        }
        let executable = try folder.writeExecutable(name: "fake-claude", contents: """
        #!/bin/sh
        echo CALL >> "$RUNTIME_ARGS_FILE"
        cat >/dev/null
        for argument in "$@"; do
          printf '<%s>\\n' "$argument" >> "$RUNTIME_ARGS_FILE"
        done
        echo 'Hello'
        echo 'world'
        """)
        let runtime = ClaudeAgentRuntime(configuration: ClaudeRuntimeConfiguration(
            executablePath: executable.path,
            model: nil,
            outputFormat: .text,
            environment: ["RUNTIME_ARGS_FILE": folder.file("args.log").path],
            shellPath: "/bin/sh"
        ))

        let events = try await collectEvents(from: await runtime.run(AgentTurnRequest(prompt: "text")))

        #expect(events.contains(.assistantDelta("Hello")))
        #expect(events.contains(.assistantDelta("world")))
        guard case .completed(let result) = events.last else {
            Issue.record("expected completion")
            return
        }
        #expect(result.finalMessage == "Hello\nworld")
        let args = try folder.stringContents(of: "args.log")
        #expect(args.contains("<--output-format>"))
        #expect(args.contains("<text>"))
    }

    @Test("runtime maps json output to a completion")
    func runtimeMapsJSONOutput() async throws {
        let folder = try TemporaryRuntimeDirectory()
        defer {
            folder.cleanup()
        }
        let executable = try folder.writeExecutable(name: "fake-claude", contents: """
        #!/bin/sh
        echo CALL >> "$RUNTIME_ARGS_FILE"
        cat >/dev/null
        for argument in "$@"; do
          printf '<%s>\\n' "$argument" >> "$RUNTIME_ARGS_FILE"
        done
        echo '{"session_id":"session-1","result":"JSON done","is_error":false}'
        """)
        let runtime = ClaudeAgentRuntime(configuration: ClaudeRuntimeConfiguration(
            executablePath: executable.path,
            model: nil,
            outputFormat: .json,
            environment: ["RUNTIME_ARGS_FILE": folder.file("args.log").path],
            shellPath: "/bin/sh"
        ))

        let events = try await collectEvents(from: await runtime.run(AgentTurnRequest(prompt: "json")))

        guard case .completed(let result) = events.last else {
            Issue.record("expected completion")
            return
        }
        #expect(result.sessionID == "session-1")
        #expect(result.finalMessage == "JSON done")
        let args = try folder.stringContents(of: "args.log")
        #expect(args.contains("<json>"))
    }

    @Test("parser maps Claude user message tools to interactions")
    func sendUserMessageToolUse() {
        let parser = ClaudeRuntimeEventParser()
        var mapper = ClaudeAgentEventMapper()
        let runtimeEvent = parser.parse(RuntimeOutputLine(
            stream: .standardOutput,
            text: #"{"type":"stream_event","session_id":"session-1","event":{"type":"content_block_start","content_block":{"type":"tool_use","id":"tool-1","name":"SendUserMessage","input":{"title":"Clarification Required","message":"Which scope?","options":[{"id":"selection","title":"Selection","system_image":"checkmark.circle","role":"primary"},{"id":"cancel","title":"Cancel","system_image":"xmark","role":"cancel"}]}}}}"#
        ))
        let events = mapper.map(runtimeEvent)

        guard case .interactionRequested(let request) = events.first else {
            Issue.record("expected interaction request")
            return
        }
        #expect(request.id == "tool-1")
        #expect(request.kind == .question)
        #expect(request.message == "Which scope?")
        #expect(request.options.map(\.id) == ["selection", "cancel"])
    }

    @Test("runtime executes fake claude CLI and preserves quoted prompt")
    func runtimeExecutesFakeCLI() async throws {
        let folder = try TemporaryRuntimeDirectory()
        defer {
            folder.cleanup()
        }
        let executable = try folder.writeExecutable(name: "fake-claude", contents: """
        #!/bin/sh
        echo CALL >> "$RUNTIME_ARGS_FILE"
        cat > "$RUNTIME_STDIN_FILE"
        for argument in "$@"; do
          printf '<%s>\\n' "$argument" >> "$RUNTIME_ARGS_FILE"
        done
        echo '{"type":"system","session_id":"session-1"}'
        echo '{"type":"stream_event","session_id":"session-1","event":{"type":"content_block_delta","delta":{"text":"Hel"}}}'
        echo '{"type":"stream_event","session_id":"session-1","event":{"type":"content_block_delta","delta":{"text":"lo"}}}'
        echo '{"type":"assistant","session_id":"session-1","message":{"content":[{"type":"text","text":"Hello"}]}}'
        echo '{"type":"result","session_id":"session-1","result":"","is_error":false,"usage":{"input_tokens":4,"cache_read_input_tokens":1,"output_tokens":2}}'
        """)
        let runtime = ClaudeAgentRuntime(configuration: ClaudeRuntimeConfiguration(
            executablePath: executable.path,
            workingDirectory: folder.url,
            model: nil,
            environment: [
                "RUNTIME_ARGS_FILE": folder.file("args.log").path,
                "RUNTIME_STDIN_FILE": folder.file("stdin.log").path,
            ],
            shellPath: "/bin/sh"
        ))

        let events = try await collectEvents(from: await runtime.run(AgentTurnRequest(prompt: "it's quoted")))

        #expect(events.contains(AgentTurnEvent.sessionStarted(AgentRuntimeSession(provider: .claudeCode, sessionID: "session-1"))))
        #expect(events.contains(AgentTurnEvent.assistantDelta("Hel")))
        #expect(events.contains(AgentTurnEvent.assistantDelta("lo")))
        #expect(events.contains(AgentTurnEvent.assistantMessage("Hello")))
        guard case .completed(let result) = events.last else {
            Issue.record("expected completion")
            return
        }
        #expect(result.finalMessage == "Hello")
        #expect(result.usage?.cachedInputTokens == 1)
        let args = try folder.stringContents(of: "args.log")
        #expect(args.contains("<-p>"))
        #expect(!args.contains("<it's quoted>"))
        #expect(args.contains("<--output-format>"))
        #expect(args.contains("<stream-json>"))
        #expect(try folder.stringContents(of: "stdin.log") == "it's quoted")
    }

    @Test("runtime reuses Claude session id on the next turn")
    func runtimeReusesSessionID() async throws {
        let folder = try TemporaryRuntimeDirectory()
        defer {
            folder.cleanup()
        }
        let executable = try folder.writeExecutable(name: "fake-claude", contents: """
        #!/bin/sh
        echo CALL >> "$RUNTIME_ARGS_FILE"
        cat >/dev/null
        for argument in "$@"; do
          printf '<%s>\\n' "$argument" >> "$RUNTIME_ARGS_FILE"
        done
        echo '{"type":"system","session_id":"session-1"}'
        echo '{"type":"assistant","session_id":"session-1","message":{"content":[{"type":"text","text":"OK"}]}}'
        echo '{"type":"result","session_id":"session-1","result":"","is_error":false}'
        """)
        let runtime = ClaudeAgentRuntime(configuration: ClaudeRuntimeConfiguration(
            executablePath: executable.path,
            model: nil,
            environment: ["RUNTIME_ARGS_FILE": folder.file("args.log").path],
            shellPath: "/bin/sh"
        ))

        _ = try await collectEvents(from: await runtime.run(AgentTurnRequest(prompt: "first")))
        _ = try await collectEvents(from: await runtime.run(AgentTurnRequest(prompt: "second")))

        let args = try folder.stringContents(of: "args.log")
        #expect(args.contains("<--resume>"))
        #expect(args.contains("<session-1>"))
    }

    @Test("runtime reuses Claude session id from result when system event is missing")
    func runtimeReusesResultOnlySessionID() async throws {
        let folder = try TemporaryRuntimeDirectory()
        defer {
            folder.cleanup()
        }
        let executable = try folder.writeExecutable(name: "fake-claude", contents: """
        #!/bin/sh
        echo CALL >> "$RUNTIME_ARGS_FILE"
        cat >/dev/null
        for argument in "$@"; do
          printf '<%s>\\n' "$argument" >> "$RUNTIME_ARGS_FILE"
        done
        echo '{"type":"result","session_id":"session-1","result":"OK","is_error":false}'
        """)
        let runtime = ClaudeAgentRuntime(configuration: ClaudeRuntimeConfiguration(
            executablePath: executable.path,
            model: nil,
            environment: ["RUNTIME_ARGS_FILE": folder.file("args.log").path],
            shellPath: "/bin/sh"
        ))

        _ = try await collectEvents(from: await runtime.run(AgentTurnRequest(prompt: "first")))
        _ = try await collectEvents(from: await runtime.run(AgentTurnRequest(prompt: "second")))

        let args = try folder.stringContents(of: "args.log")
        #expect(args.contains("<--resume>"))
        #expect(args.contains("<session-1>"))
    }

    @Test("runtime surfaces Claude result error as AgentTurnFailure")
    func runtimeSurfacesResultError() async throws {
        let folder = try TemporaryRuntimeDirectory()
        defer {
            folder.cleanup()
        }
        let executable = try folder.writeExecutable(name: "fake-claude", contents: """
        #!/bin/sh
        cat >/dev/null
        echo '{"type":"result","session_id":"session-1","result":"tool failed","is_error":true}'
        """)
        let runtime = ClaudeAgentRuntime(configuration: ClaudeRuntimeConfiguration(
            executablePath: executable.path,
            model: nil,
            shellPath: "/bin/sh"
        ))

        do {
            _ = try await collectEvents(from: await runtime.run(AgentTurnRequest(prompt: "fail")))
            Issue.record("expected AgentTurnFailure")
        } catch let failure as AgentTurnFailure {
            #expect(failure.message == "tool failed")
        }
    }

    @Test("runtime throws process exit when claude exits without mapped failure")
    func runtimeThrowsProcessExit() async throws {
        let folder = try TemporaryRuntimeDirectory()
        defer {
            folder.cleanup()
        }
        let executable = try folder.writeExecutable(name: "fake-claude", contents: """
        #!/bin/sh
        cat >/dev/null
        exit 9
        """)
        let runtime = ClaudeAgentRuntime(configuration: ClaudeRuntimeConfiguration(
            executablePath: executable.path,
            model: nil,
            shellPath: "/bin/sh"
        ))

        do {
            _ = try await collectEvents(from: await runtime.run(AgentTurnRequest(prompt: "fail")))
            Issue.record("expected process exit")
        } catch let error as AgentRuntimeProcessError {
            #expect(error == .processExited(9))
        }
    }

    @Test("cancel terminates a running claude process")
    func cancelTerminatesProcess() async throws {
        let folder = try TemporaryRuntimeDirectory()
        defer {
            folder.cleanup()
        }
        let terminated = folder.file("terminated")
        let executable = try folder.writeExecutable(name: "fake-claude", contents: """
        #!/bin/sh
        trap 'echo terminated > "$RUNTIME_TERMINATED_FILE"; exit 0' TERM
        cat >/dev/null
        echo '{"type":"system","session_id":"session-1"}'
        while true; do sleep 1; done
        """)
        let runtime = ClaudeAgentRuntime(configuration: ClaudeRuntimeConfiguration(
            executablePath: executable.path,
            model: nil,
            environment: ["RUNTIME_TERMINATED_FILE": terminated.path],
            shellPath: "/bin/sh"
        ))
        let stream = await runtime.run(AgentTurnRequest(prompt: "hang"))
        var iterator = stream.makeAsyncIterator()
        let firstEvent = try await iterator.next()
        #expect(firstEvent == .sessionStarted(AgentRuntimeSession(provider: .claudeCode, sessionID: "session-1")))

        await runtime.cancel()

        #expect(await waitForFile(terminated))
        await drainCancelledStream(&iterator)
    }
}
