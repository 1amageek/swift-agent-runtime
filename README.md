# swift-agent-runtime

`swift-agent-runtime` provides Codex and Claude Code runtime adapters for
`AgentMesh.AgentRuntime`.

The package is independent from `swift-codex` and `swift-claude-code`. It uses
the public command-line tools directly and contains its own configuration,
process runner, event mapping, session reuse, cancellation, and runtime
switching logic.

```mermaid
flowchart LR
    Mesh["AgentMesh.AgentRuntime"] <-- Codex["CodexAgentRuntime"]
    Mesh <-- Claude["ClaudeAgentRuntime"]
    Switch["SwitchableAgentRuntime"] --> Codex
    Switch --> Claude
    Codex --> CodexCLI["codex CLI"]
    Claude --> ClaudeCLI["claude CLI"]
```

## Package

```swift
.package(url: "https://github.com/1amageek/swift-agent-runtime.git", branch: "main")
```

```swift
.product(name: "SwiftAgentRuntime", package: "swift-agent-runtime")
```

## Requirements

| Runtime | Requirement |
|---|---|
| `CodexAgentRuntime` | `codex` must be available on `PATH`, or `executablePath` must be provided |
| `ClaudeAgentRuntime` | `claude` must be available on `PATH`, or `executablePath` must be provided |
| Package | macOS 15+, Swift 6.2+ |

## Responsibilities

| Type | Responsibility |
|---|---|
| `CodexAgentRuntime` | Runs `codex exec`, maps JSON/text output to `AgentTurnEvent`, and resumes threads |
| `ClaudeAgentRuntime` | Runs `claude -p`, maps stream JSON output to `AgentTurnEvent`, and resumes sessions |
| `SwitchableAgentRuntime` | Switches between Codex and Claude Code while keeping cancellation targeted to the active run |
| `RuntimeProcessRunner` | Runs one CLI process at a time, streams stdout/stderr lines, and supports cancellation |
| `CodexRuntimeConfiguration` | Builds Codex CLI arguments |
| `ClaudeRuntimeConfiguration` | Builds Claude Code CLI arguments |

## Basic Usage

```swift
import AgentMesh
import SwiftAgentRuntime

let runtime = CodexAgentRuntime(configuration: CodexRuntimeConfiguration(
    workingDirectory: URL(fileURLWithPath: "/path/to/project")
))

let stream = await runtime.run(AgentTurnRequest(
    prompt: "Inspect the project and summarize the highest-risk issue."
))

for try await event in stream {
    switch event {
    case .assistantDelta(let text):
        print(text, terminator: "")
    case .assistantMessage(let text):
        print(text)
    case .completed(let result):
        print(result.finalMessage)
    case .failed(let failure):
        throw failure
    case .sessionStarted, .activity, .interactionRequested:
        break
    }
}
```

## Switching Runtimes

```swift
let runtime = SwitchableAgentRuntime(selection: .codex)

let codexStream = await runtime.run(AgentTurnRequest(prompt: "Implement the change."))

await runtime.use(.claudeCode)
let claudeStream = await runtime.run(AgentTurnRequest(prompt: "Review the change."))
```

`cancelCurrent()` and `respond(to:)` target the active run even if the selected
runtime changes while a turn is in flight.

## Configuration Notes

The default configurations are intended for autonomous local agent execution:

| Runtime | Default behavior |
|---|---|
| Codex | Uses `danger-full-access`, bypasses approvals and sandbox, skips git repository check |
| Claude Code | Uses `--dangerously-skip-permissions` and `--output-format stream-json` |

Applications that need user-mediated approval should construct explicit
configurations and provide an interaction UI through `AgentTurnCoordinator`.

## Testing

```bash
swift test
```

