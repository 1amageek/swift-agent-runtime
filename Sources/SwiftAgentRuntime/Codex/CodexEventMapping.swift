import Foundation

public struct CodexRuntimeEvent: Sendable, Hashable {
    public var kind: Kind

    public enum Kind: Sendable, Hashable {
        case threadStarted(String)
        case turnStarted
        case itemStarted(type: String, detail: String?)
        case itemCompleted(type: String, text: String?)
        case interactionRequested(AgentInteractionRequest)
        case turnCompleted(AgentUsage?)
        case turnFailed(String)
        case error(String)
        case diagnostic(RuntimeOutputStream, String)
        case raw(String)
    }
}

public struct CodexRuntimeEventParser: Sendable {

    public init() {}

    public func parse(_ line: RuntimeOutputLine) -> CodexRuntimeEvent {
        let trimmed = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.first == "{",
              let data = trimmed.data(using: .utf8),
              let object = jsonObject(from: data),
              let type = object["type"] as? String else {
            return CodexRuntimeEvent(kind: .diagnostic(line.stream, line.text))
        }

        switch type {
        case "thread.started":
            return CodexRuntimeEvent(kind: .threadStarted(object["thread_id"] as? String ?? ""))
        case "turn.started":
            return CodexRuntimeEvent(kind: .turnStarted)
        case "item.started":
            let item = object["item"] as? [String: Any] ?? [:]
            return CodexRuntimeEvent(kind: .itemStarted(
                type: item["type"] as? String ?? "item",
                detail: item["text"] as? String
            ))
        case "item.completed":
            let item = object["item"] as? [String: Any] ?? [:]
            return CodexRuntimeEvent(kind: .itemCompleted(
                type: item["type"] as? String ?? "item",
                text: item["text"] as? String
            ))
        case "interaction.requested", "permission.requested", "approval.requested", "question.requested":
            return CodexRuntimeEvent(kind: .interactionRequested(parseInteractionRequest(object, type: type)))
        case "turn.completed":
            return CodexRuntimeEvent(kind: .turnCompleted(parseUsage(object["usage"] as? [String: Any])))
        case "turn.failed":
            let error = object["error"] as? [String: Any]
            return CodexRuntimeEvent(kind: .turnFailed(error?["message"] as? String ?? "Codex turn failed."))
        case "error":
            return CodexRuntimeEvent(kind: .error(object["message"] as? String ?? "Codex error."))
        default:
            return CodexRuntimeEvent(kind: .raw(type))
        }
    }

    private func jsonObject(from data: Data) -> [String: Any]? {
        do {
            return try JSONSerialization.jsonObject(with: data) as? [String: Any]
        } catch {
            return nil
        }
    }

    private func parseUsage(_ usage: [String: Any]?) -> AgentUsage? {
        guard let usage else {
            return nil
        }
        return AgentUsage(
            inputTokens: usage["input_tokens"] as? Int,
            outputTokens: usage["output_tokens"] as? Int,
            cachedInputTokens: usage["cached_input_tokens"] as? Int
        )
    }

    private func parseInteractionRequest(_ object: [String: Any], type: String) -> AgentInteractionRequest {
        let payload = object["request"] as? [String: Any] ?? object
        let kind = type.contains("question") ? AgentInteractionRequest.Kind.question : .permission
        let id = payload["id"] as? String
            ?? object["id"] as? String
            ?? UUID().uuidString
        let title = payload["title"] as? String
            ?? (kind == .question ? "Clarification Required" : "Permission Required")
        let message = payload["message"] as? String
            ?? payload["prompt"] as? String
            ?? payload["question"] as? String
            ?? "The agent needs your decision before continuing."
        return AgentInteractionRequest(
            id: id,
            kind: kind,
            title: title,
            message: message,
            details: parseInteractionDetails(payload),
            options: parseInteractionOptions(payload, kind: kind)
        )
    }

    private func parseInteractionDetails(_ payload: [String: Any]) -> [AgentInteractionDetail] {
        if let details = payload["details"] as? [[String: Any]] {
            return details.compactMap { item in
                guard let label = item["label"] as? String,
                      let value = item["value"] as? String else {
                    return nil
                }
                return AgentInteractionDetail(id: item["id"] as? String, label: label, value: value)
            }
        }

        var details: [AgentInteractionDetail] = []
        for key in ["command", "tool", "path", "cwd", "scope"] {
            if let value = payload[key] as? String, !value.isEmpty {
                details.append(AgentInteractionDetail(label: key.capitalized, value: value))
            }
        }
        return details
    }

    private func parseInteractionOptions(
        _ payload: [String: Any],
        kind: AgentInteractionRequest.Kind
    ) -> [AgentInteractionOption] {
        if let options = payload["options"] as? [[String: Any]] {
            let parsed = options.compactMap { item -> AgentInteractionOption? in
                guard let id = item["id"] as? String,
                      let title = item["title"] as? String else {
                    return nil
                }
                let role = AgentInteractionOption.Role(rawValue: item["role"] as? String ?? "") ?? .secondary
                return AgentInteractionOption(
                    id: id,
                    title: title,
                    systemImage: item["systemImage"] as? String ?? item["system_image"] as? String ?? "circle",
                    role: role
                )
            }
            if !parsed.isEmpty {
                return parsed
            }
        }
        return kind == .permission ? [.allowOnce, .deny] : [.cancel]
    }
}

public struct CodexAgentEventMapper: AgentTurnEventMapping {

    private var sessionID: String?
    private var finalMessage: String

    public init() {
        self.sessionID = nil
        self.finalMessage = ""
    }

    public mutating func map(_ event: CodexRuntimeEvent) -> [AgentTurnEvent] {
        switch event.kind {
        case .threadStarted(let threadID):
            sessionID = threadID
            return [.sessionStarted(AgentRuntimeSession(provider: .codex, sessionID: threadID))]
        case .turnStarted:
            return [.activity(AgentRuntimeActivity(title: "Turn started"))]
        case .itemStarted(let type, let detail):
            return [.activity(AgentRuntimeActivity(title: "Started \(type)", detail: detail))]
        case .itemCompleted(let type, let text):
            guard type == "agent_message", let text, !text.isEmpty else {
                return [.activity(AgentRuntimeActivity(title: "Completed \(type)", detail: text))]
            }
            finalMessage = text
            return [.assistantMessage(text)]
        case .interactionRequested(let request):
            return [.interactionRequested(request)]
        case .turnCompleted(let usage):
            return [.completed(AgentTurnResult(sessionID: sessionID, finalMessage: finalMessage, usage: usage))]
        case .turnFailed(let message):
            return [.failed(AgentTurnFailure(message))]
        case .error(let message):
            return [.activity(AgentRuntimeActivity(title: "Error", detail: message))]
        case .diagnostic(let stream, let line):
            return [.activity(AgentRuntimeActivity(title: stream.rawValue, detail: line))]
        case .raw(let type):
            return [.activity(AgentRuntimeActivity(title: type))]
        }
    }
}
