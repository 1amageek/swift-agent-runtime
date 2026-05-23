import Foundation

public struct ClaudeRuntimeEvent: Sendable, Hashable {
    public var kind: Kind

    public enum Kind: Sendable, Hashable {
        case system(sessionID: String)
        case status(String)
        case textDelta(String)
        case toolUseStart(String)
        case interactionRequested(AgentInteractionRequest)
        case messageDelta(String)
        case assistantMessage(String)
        case toolResult(String?)
        case result(sessionID: String, message: String, isError: Bool, failure: String, usage: AgentUsage?)
        case ignored
        case diagnostic(RuntimeOutputStream, String)
    }
}

public struct ClaudeRuntimeEventParser: Sendable {

    public init() {}

    public func parse(_ line: RuntimeOutputLine) -> ClaudeRuntimeEvent {
        let trimmed = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.first == "{",
              let data = trimmed.data(using: .utf8),
              let object = jsonObject(from: data) else {
            return ClaudeRuntimeEvent(kind: .diagnostic(line.stream, line.text))
        }

        guard let type = object["type"] as? String else {
            if object["result"] != nil || object["session_id"] != nil {
                return parseResult(object)
            }
            return ClaudeRuntimeEvent(kind: .diagnostic(line.stream, line.text))
        }

        switch type {
        case "system":
            let subtype = object["subtype"] as? String
            if subtype == "status" {
                return ClaudeRuntimeEvent(kind: .status(object["status"] as? String ?? "status"))
            }
            return ClaudeRuntimeEvent(kind: .system(sessionID: object["session_id"] as? String ?? ""))
        case "stream_event":
            return parseStreamEvent(object)
        case "assistant":
            return ClaudeRuntimeEvent(kind: .assistantMessage(parseAssistantText(object)))
        case "user":
            return ClaudeRuntimeEvent(kind: .toolResult(parseToolResultIDs(object)))
        case "result":
            return parseResult(object)
        case "rate_limit_event":
            return ClaudeRuntimeEvent(kind: .ignored)
        default:
            return ClaudeRuntimeEvent(kind: .diagnostic(line.stream, line.text))
        }
    }

    private func parseStreamEvent(_ object: [String: Any]) -> ClaudeRuntimeEvent {
        let event = object["event"] as? [String: Any] ?? [:]
        switch event["type"] as? String {
        case "content_block_delta":
            let delta = event["delta"] as? [String: Any] ?? [:]
            return ClaudeRuntimeEvent(kind: .textDelta(delta["text"] as? String ?? ""))
        case "content_block_start":
            let contentBlock = event["content_block"] as? [String: Any] ?? [:]
            if contentBlock["type"] as? String == "tool_use" {
                if let request = parseInteractionRequest(contentBlock) {
                    return ClaudeRuntimeEvent(kind: .interactionRequested(request))
                }
                return ClaudeRuntimeEvent(kind: .toolUseStart(contentBlock["name"] as? String ?? "tool"))
            }
            return ClaudeRuntimeEvent(kind: .ignored)
        case "message_delta":
            let delta = event["delta"] as? [String: Any] ?? [:]
            return ClaudeRuntimeEvent(kind: .messageDelta(delta["stop_reason"] as? String ?? ""))
        default:
            return ClaudeRuntimeEvent(kind: .ignored)
        }
    }

    private func parseAssistantText(_ object: [String: Any]) -> String {
        let message = object["message"] as? [String: Any] ?? [:]
        let content = message["content"] as? [[String: Any]] ?? []
        return content.compactMap { block in
            guard block["type"] as? String == "text" else {
                return nil
            }
            return block["text"] as? String
        }.joined()
    }

    private func parseInteractionRequest(_ contentBlock: [String: Any]) -> AgentInteractionRequest? {
        let toolName = contentBlock["name"] as? String ?? ""
        guard toolName == "SendUserMessage" || toolName == "AskUserQuestion" else {
            return nil
        }
        let input = contentBlock["input"] as? [String: Any] ?? [:]
        let message = input["message"] as? String
            ?? input["question"] as? String
            ?? input["prompt"] as? String
            ?? "The agent needs your decision before continuing."
        let kind: AgentInteractionRequest.Kind = toolName == "AskUserQuestion" ? .question : .question
        return AgentInteractionRequest(
            id: contentBlock["id"] as? String ?? UUID().uuidString,
            kind: kind,
            title: input["title"] as? String ?? "Clarification Required",
            message: message,
            details: parseInteractionDetails(input),
            options: parseInteractionOptions(input)
        )
    }

    private func parseInteractionDetails(_ input: [String: Any]) -> [AgentInteractionDetail] {
        guard let details = input["details"] as? [[String: Any]] else {
            return []
        }
        return details.compactMap { item in
            guard let label = item["label"] as? String,
                  let value = item["value"] as? String else {
                return nil
            }
            return AgentInteractionDetail(id: item["id"] as? String, label: label, value: value)
        }
    }

    private func parseInteractionOptions(_ input: [String: Any]) -> [AgentInteractionOption] {
        guard let options = input["options"] as? [[String: Any]] else {
            return [.cancel]
        }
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
        return parsed.isEmpty ? [.cancel] : parsed
    }

    private func parseToolResultIDs(_ object: [String: Any]) -> String? {
        let message = object["message"] as? [String: Any] ?? [:]
        let content = message["content"] as? [[String: Any]] ?? []
        let ids = content.compactMap { block -> String? in
            guard block["type"] as? String == "tool_result" else {
                return nil
            }
            return block["tool_use_id"] as? String
        }
        let joined = ids.joined(separator: ", ")
        return joined.isEmpty ? nil : joined
    }

    private func parseResult(_ object: [String: Any]) -> ClaudeRuntimeEvent {
        let result = object["result"] as? String ?? ""
        let stopReason = object["stop_reason"] as? String ?? ""
        let subtype = object["subtype"] as? String ?? ""
        let failure = !result.isEmpty ? result : (!stopReason.isEmpty ? stopReason : subtype)
        return ClaudeRuntimeEvent(kind: .result(
            sessionID: object["session_id"] as? String ?? "",
            message: result,
            isError: object["is_error"] as? Bool ?? false,
            failure: failure.isEmpty ? "Claude Code turn failed." : failure,
            usage: parseUsage(object["usage"] as? [String: Any])
        ))
    }

    private func parseUsage(_ usage: [String: Any]?) -> AgentUsage? {
        guard let usage else { return nil }
        return AgentUsage(
            inputTokens: usage["input_tokens"] as? Int,
            outputTokens: usage["output_tokens"] as? Int,
            cachedInputTokens: usage["cache_read_input_tokens"] as? Int
        )
    }

    private func jsonObject(from data: Data) -> [String: Any]? {
        do {
            return try JSONSerialization.jsonObject(with: data) as? [String: Any]
        } catch {
            return nil
        }
    }
}

public struct ClaudeAgentEventMapper: AgentTurnEventMapping {

    private var sessionID: String?
    private var finalMessage: String

    public init() {
        self.sessionID = nil
        self.finalMessage = ""
    }

    public mutating func map(_ event: ClaudeRuntimeEvent) -> [AgentTurnEvent] {
        switch event.kind {
        case .system(let sessionID):
            self.sessionID = sessionID
            return [.sessionStarted(AgentRuntimeSession(provider: .claudeCode, sessionID: sessionID))]
        case .status(let status):
            return [.activity(AgentRuntimeActivity(title: status))]
        case .textDelta(let text):
            return text.isEmpty ? [] : [.assistantDelta(text)]
        case .toolUseStart(let name):
            return [.activity(AgentRuntimeActivity(title: "Tool use started", detail: name))]
        case .interactionRequested(let request):
            return [.interactionRequested(request)]
        case .messageDelta(let stopReason):
            return stopReason.isEmpty ? [] : [.activity(AgentRuntimeActivity(title: "Message delta", detail: stopReason))]
        case .assistantMessage(let message):
            guard !message.isEmpty else { return [] }
            finalMessage = message
            return [.assistantMessage(message)]
        case .toolResult(let detail):
            return [.activity(AgentRuntimeActivity(title: "Tool result", detail: detail))]
        case .result(let sessionID, let message, let isError, let failure, let usage):
            if isError {
                return [.failed(AgentTurnFailure(failure))]
            }
            let final = message.isEmpty ? finalMessage : message
            return [.completed(AgentTurnResult(
                sessionID: self.sessionID ?? sessionID,
                finalMessage: final,
                usage: usage
            ))]
        case .ignored:
            return []
        case .diagnostic(let stream, let line):
            return [.activity(AgentRuntimeActivity(title: stream.rawValue, detail: line))]
        }
    }
}
