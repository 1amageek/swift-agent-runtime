import Foundation
import SwiftAgentRuntime
import Testing

@Suite("Codex runtime", .serialized)
struct CodexRuntimeTests {

    @Test("configuration emits exec flags documented by codex help")
    func execArguments() {
        let configuration = CodexRuntimeConfiguration(
            executablePath: "/opt/homebrew/bin/codex",
            workingDirectory: URL(fileURLWithPath: "/tmp/project", isDirectory: true),
            model: "gpt-test",
            askForApproval: .onRequest,
            bypassApprovalsAndSandbox: false,
            ignoreUserConfig: true,
            ignoreRules: true,
            profileV2: "automation",
            color: .never,
            strictConfig: true,
            bypassHookTrust: true,
            enabledFeatures: ["web"],
            disabledFeatures: ["old"]
        )

        let arguments = configuration.arguments(resumeThreadID: nil)

        #expect(arguments == [
            "--ask-for-approval", "on-request",
            "exec",
            "--json",
            "--strict-config",
            "--enable", "web",
            "--disable", "old",
            "--model", "gpt-test",
            "--sandbox", "danger-full-access",
            "--dangerously-bypass-hook-trust",
            "--skip-git-repo-check",
            "--ignore-user-config",
            "--ignore-rules",
            "--profile-v2", "automation",
            "--color", "never",
            "--cd", "/tmp/project",
            "-"
        ])
    }

    @Test("configuration emits resume flags")
    func resumeArguments() {
        let configuration = CodexRuntimeConfiguration(
            executablePath: "/opt/homebrew/bin/codex",
            model: "gpt-test",
            ephemeral: true,
            outputSchema: URL(fileURLWithPath: "/tmp/schema.json"),
            includeAllResumeSessions: true
        )

        let arguments = configuration.arguments(resumeThreadID: "thread-1")

        #expect(arguments == [
            "exec",
            "resume",
            "--json",
            "--model", "gpt-test",
            "--dangerously-bypass-approvals-and-sandbox",
            "--skip-git-repo-check",
            "--ephemeral",
            "--all",
            "--output-schema", "/tmp/schema.json",
            "thread-1",
            "-"
        ])
    }

    @Test("parser and mapper convert Codex JSONL to AgentMesh events")
    func parserAndMapper() {
        let parser = CodexRuntimeEventParser()
        var mapper = CodexAgentEventMapper()
        let lines = [
            RuntimeOutputLine(stream: .standardOutput, text: #"{"type":"thread.started","thread_id":"thread-1"}"#),
            RuntimeOutputLine(stream: .standardOutput, text: #"{"type":"item.completed","item":{"type":"agent_message","text":"Done"}}"#),
            RuntimeOutputLine(stream: .standardOutput, text: #"{"type":"turn.completed","usage":{"input_tokens":1,"cached_input_tokens":2,"output_tokens":3}}"#),
        ]
        let events = lines.flatMap { mapper.map(parser.parse($0)) }

        #expect(events[0] == .sessionStarted(AgentRuntimeSession(provider: .codex, sessionID: "thread-1")))
        #expect(events[1] == .assistantMessage("Done"))
        guard case .completed(let result) = events[2] else {
            Issue.record("expected completion")
            return
        }
        #expect(result.finalMessage == "Done")
        #expect(result.usage?.inputTokens == 1)
        #expect(result.usage?.cachedInputTokens == 2)
        #expect(result.usage?.outputTokens == 3)
    }

    @Test("parser preserves non JSON diagnostics")
    func diagnostic() {
        let parser = CodexRuntimeEventParser()
        var mapper = CodexAgentEventMapper()
        let event = parser.parse(RuntimeOutputLine(stream: .standardError, text: "WARN state db"))

        #expect(mapper.map(event) == [
            .activity(AgentRuntimeActivity(title: "standardError", detail: "WARN state db"))
        ])
    }

    @Test("parser maps Codex permission requests to interactions")
    func permissionRequest() {
        let parser = CodexRuntimeEventParser()
        var mapper = CodexAgentEventMapper()
        let runtimeEvent = parser.parse(RuntimeOutputLine(
            stream: .standardOutput,
            text: #"{"type":"permission.requested","request":{"id":"request-1","title":"Permission Required","message":"Run command?","command":"swift test"}}"#
        ))
        let events = mapper.map(runtimeEvent)

        guard case .interactionRequested(let request) = events.first else {
            Issue.record("expected interaction request")
            return
        }
        #expect(request.id == "request-1")
        #expect(request.kind == .permission)
        #expect(request.message == "Run command?")
        #expect(request.details == [AgentInteractionDetail(label: "Command", value: "swift test")])
        #expect(request.options == [.allowOnce, .deny])
    }

    @Test("runtime executes fake codex CLI and maps stdout stderr and stdin")
    func runtimeExecutesFakeCLI() async throws {
        let folder = try TemporaryRuntimeDirectory()
        defer {
            folder.cleanup()
        }
        let executable = try folder.writeExecutable(name: "fake-codex", contents: """
        #!/bin/sh
        printf 'CALL %s\\n' "$*" >> "$RUNTIME_ARGS_FILE"
        cat > "$RUNTIME_STDIN_FILE"
        echo "codex diagnostic" >&2
        echo '{"type":"thread.started","thread_id":"thread-1"}'
        echo '{"type":"item.completed","item":{"type":"agent_message","text":"Codex OK"}}'
        echo '{"type":"turn.completed","usage":{"input_tokens":4,"cached_input_tokens":1,"output_tokens":2}}'
        """)
        let configuration = CodexRuntimeConfiguration(
            executablePath: executable.path,
            workingDirectory: folder.url,
            model: nil,
            environment: [
                "RUNTIME_ARGS_FILE": folder.file("args.log").path,
                "RUNTIME_STDIN_FILE": folder.file("stdin.log").path,
            ]
        )
        let runtime = CodexAgentRuntime(configuration: configuration)

        let events = try await collectEvents(from: await runtime.run(AgentTurnRequest(prompt: "Inspect this.")))

        #expect(events.contains(.sessionStarted(AgentRuntimeSession(provider: .codex, sessionID: "thread-1"))))
        #expect(events.contains(.assistantMessage("Codex OK")))
        #expect(events.contains(.activity(AgentRuntimeActivity(title: "standardError", detail: "codex diagnostic"))))
        guard let completion = events.first(where: { event in
            if case .completed = event {
                return true
            }
            return false
        }), case .completed(let result) = completion else {
            Issue.record("expected completion")
            return
        }
        #expect(result.finalMessage == "Codex OK")
        #expect(result.usage?.inputTokens == 4)
        #expect(try folder.stringContents(of: "stdin.log") == "Inspect this.")
        #expect(try folder.stringContents(of: "args.log").contains("exec --json"))
    }

    @Test("runtime reuses Codex thread id on the next turn")
    func runtimeReusesThreadID() async throws {
        let folder = try TemporaryRuntimeDirectory()
        defer {
            folder.cleanup()
        }
        let executable = try folder.writeExecutable(name: "fake-codex", contents: """
        #!/bin/sh
        printf 'CALL %s\\n' "$*" >> "$RUNTIME_ARGS_FILE"
        cat >/dev/null
        echo '{"type":"thread.started","thread_id":"thread-1"}'
        echo '{"type":"item.completed","item":{"type":"agent_message","text":"OK"}}'
        echo '{"type":"turn.completed"}'
        """)
        let runtime = CodexAgentRuntime(configuration: CodexRuntimeConfiguration(
            executablePath: executable.path,
            model: nil,
            environment: ["RUNTIME_ARGS_FILE": folder.file("args.log").path]
        ))

        _ = try await collectEvents(from: await runtime.run(AgentTurnRequest(prompt: "first")))
        _ = try await collectEvents(from: await runtime.run(AgentTurnRequest(prompt: "second")))

        let args = try folder.stringContents(of: "args.log")
        #expect(args.contains("CALL exec --json"))
        #expect(args.contains("CALL exec resume --json"))
        #expect(args.contains("thread-1"))
    }

    @Test("runtime surfaces Codex turn failure as AgentTurnFailure")
    func runtimeSurfacesTurnFailure() async throws {
        let folder = try TemporaryRuntimeDirectory()
        defer {
            folder.cleanup()
        }
        let executable = try folder.writeExecutable(name: "fake-codex", contents: """
        #!/bin/sh
        cat >/dev/null
        echo '{"type":"turn.failed","error":{"message":"model failed"}}'
        """)
        let runtime = CodexAgentRuntime(configuration: CodexRuntimeConfiguration(
            executablePath: executable.path,
            model: nil
        ))

        do {
            _ = try await collectEvents(from: await runtime.run(AgentTurnRequest(prompt: "fail")))
            Issue.record("expected AgentTurnFailure")
        } catch let failure as AgentTurnFailure {
            #expect(failure.message == "model failed")
        }
    }

    @Test("runtime throws process exit when codex exits without mapped failure")
    func runtimeThrowsProcessExit() async throws {
        let folder = try TemporaryRuntimeDirectory()
        defer {
            folder.cleanup()
        }
        let executable = try folder.writeExecutable(name: "fake-codex", contents: """
        #!/bin/sh
        cat >/dev/null
        exit 7
        """)
        let runtime = CodexAgentRuntime(configuration: CodexRuntimeConfiguration(
            executablePath: executable.path,
            model: nil
        ))

        do {
            _ = try await collectEvents(from: await runtime.run(AgentTurnRequest(prompt: "fail")))
            Issue.record("expected process exit")
        } catch let error as AgentRuntimeProcessError {
            #expect(error == .processExited(7))
        }
    }

    @Test("cancel terminates a running codex process")
    func cancelTerminatesProcess() async throws {
        let folder = try TemporaryRuntimeDirectory()
        defer {
            folder.cleanup()
        }
        let terminated = folder.file("terminated")
        let executable = try folder.writeExecutable(name: "fake-codex", contents: """
        #!/bin/sh
        trap 'echo terminated > "$RUNTIME_TERMINATED_FILE"; exit 0' TERM
        cat >/dev/null
        echo '{"type":"thread.started","thread_id":"thread-1"}'
        while true; do sleep 1; done
        """)
        let runtime = CodexAgentRuntime(configuration: CodexRuntimeConfiguration(
            executablePath: executable.path,
            model: nil,
            environment: ["RUNTIME_TERMINATED_FILE": terminated.path]
        ))
        let stream = await runtime.run(AgentTurnRequest(prompt: "hang"))
        var iterator = stream.makeAsyncIterator()
        let firstEvent = try await iterator.next()
        #expect(firstEvent == .sessionStarted(AgentRuntimeSession(provider: .codex, sessionID: "thread-1")))

        await runtime.cancel()

        #expect(await waitForFile(terminated))
        await drainCancelledStream(&iterator)
    }

    @Test("runtime rejects a concurrent turn on the same runner")
    func rejectsConcurrentTurn() async throws {
        let folder = try TemporaryRuntimeDirectory()
        defer {
            folder.cleanup()
        }
        let terminated = folder.file("terminated")
        let executable = try folder.writeExecutable(name: "fake-codex", contents: """
        #!/bin/sh
        trap 'echo terminated > "$RUNTIME_TERMINATED_FILE"; exit 0' TERM
        cat >/dev/null
        echo '{"type":"thread.started","thread_id":"thread-1"}'
        while true; do sleep 1; done
        """)
        let runtime = CodexAgentRuntime(configuration: CodexRuntimeConfiguration(
            executablePath: executable.path,
            model: nil,
            environment: ["RUNTIME_TERMINATED_FILE": terminated.path]
        ))
        let firstStream = await runtime.run(AgentTurnRequest(prompt: "first"))
        var firstIterator = firstStream.makeAsyncIterator()
        let firstEvent = try await firstIterator.next()
        #expect(firstEvent == .sessionStarted(AgentRuntimeSession(provider: .codex, sessionID: "thread-1")))

        let secondStream = await runtime.run(AgentTurnRequest(prompt: "second"))
        do {
            _ = try await collectEvents(from: secondStream)
            Issue.record("expected already running error")
        } catch let error as AgentRuntimeProcessError {
            #expect(error == .alreadyRunning)
        }

        try await Task.sleep(for: .milliseconds(100))
        #expect(!FileManager.default.fileExists(atPath: terminated.path))

        await runtime.cancel()

        #expect(await waitForFile(terminated))
        await drainCancelledStream(&firstIterator)
    }

    @Test("runtime reports unsupported interaction responses")
    func interactionResponseUnsupported() async throws {
        let runtime = CodexAgentRuntime(configuration: CodexRuntimeConfiguration(model: nil))

        do {
            try await runtime.respond(to: AgentInteractionResponse(requestID: "request-1", optionID: "allow_once"))
            Issue.record("expected unsupported interaction response")
        } catch let error as AgentInteractionResponseError {
            #expect(error == .unsupported(.codex))
        }
    }
}
