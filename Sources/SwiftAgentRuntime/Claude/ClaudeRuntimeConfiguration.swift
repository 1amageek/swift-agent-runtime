import Foundation

public struct ClaudeRuntimeConfiguration: Sendable, Equatable {

    public var executablePath: String
    public var workingDirectory: URL?
    public var model: String?
    public var fallbackModel: String?
    public var agent: String?
    public var agentsJSON: String?
    public var allowedTools: [String]
    public var disallowedTools: [String]
    public var tools: [String]
    public var maxTurns: Int?
    public var systemPrompt: String?
    public var appendSystemPrompt: String?
    public var permissionMode: String?
    public var dangerouslySkipPermissions: Bool
    public var allowDangerouslySkipPermissions: Bool
    public var bare: Bool
    public var betas: [String]
    public var brief: Bool
    public var chrome: Bool?
    public var continueLatestConversation: Bool
    public var debugFilter: String?
    public var debugFile: URL?
    public var disableSlashCommands: Bool
    public var effort: ClaudeEffort?
    public var excludeDynamicSystemPromptSections: Bool
    public var fileSpecs: [String]
    public var fromPR: ClaudeOptionalValue?
    public var ide: Bool
    public var includeHookEvents: Bool
    public var includePartialMessages: Bool
    public var inputFormat: ClaudeInputFormat?
    public var jsonSchema: String?
    public var maxBudgetUSD: String?
    public var additionalDirectories: [URL]
    public var mcpConfigs: [String]
    public var mcpConfigPath: URL?
    public var strictMCPConfig: Bool
    public var sessionID: String?
    public var name: String?
    public var forkSession: Bool
    public var disableSessionPersistence: Bool
    public var pluginDirectories: [URL]
    public var pluginURLs: [String]
    public var remoteControl: ClaudeOptionalValue?
    public var remoteControlSessionNamePrefix: String?
    public var replayUserMessages: Bool
    public var settingSources: [String]
    public var settings: String?
    public var tmux: ClaudeOptionalValue?
    public var verbose: Bool
    public var worktree: ClaudeOptionalValue?
    public var outputFormat: ClaudeOutputFormat
    public var environment: [String: String]
    public var additionalFlags: [String]
    public var enforceOAuthOnly: Bool
    public var raiseFileDescriptorLimit: Bool
    public var shellPath: String

    public init(
        executablePath: String? = nil,
        workingDirectory: URL? = nil,
        model: String? = nil,
        fallbackModel: String? = nil,
        agent: String? = nil,
        agentsJSON: String? = nil,
        allowedTools: [String] = [],
        disallowedTools: [String] = [],
        tools: [String] = [],
        maxTurns: Int? = nil,
        systemPrompt: String? = nil,
        appendSystemPrompt: String? = nil,
        permissionMode: String? = nil,
        dangerouslySkipPermissions: Bool = true,
        allowDangerouslySkipPermissions: Bool = false,
        bare: Bool = false,
        betas: [String] = [],
        brief: Bool = false,
        chrome: Bool? = nil,
        continueLatestConversation: Bool = false,
        debugFilter: String? = nil,
        debugFile: URL? = nil,
        disableSlashCommands: Bool = false,
        effort: ClaudeEffort? = nil,
        excludeDynamicSystemPromptSections: Bool = false,
        fileSpecs: [String] = [],
        fromPR: ClaudeOptionalValue? = nil,
        ide: Bool = false,
        includeHookEvents: Bool = false,
        includePartialMessages: Bool = true,
        inputFormat: ClaudeInputFormat? = nil,
        jsonSchema: String? = nil,
        maxBudgetUSD: String? = nil,
        additionalDirectories: [URL] = [],
        mcpConfigs: [String] = [],
        mcpConfigPath: URL? = nil,
        strictMCPConfig: Bool = false,
        sessionID: String? = nil,
        name: String? = nil,
        forkSession: Bool = false,
        disableSessionPersistence: Bool = false,
        pluginDirectories: [URL] = [],
        pluginURLs: [String] = [],
        remoteControl: ClaudeOptionalValue? = nil,
        remoteControlSessionNamePrefix: String? = nil,
        replayUserMessages: Bool = false,
        settingSources: [String] = [],
        settings: String? = nil,
        tmux: ClaudeOptionalValue? = nil,
        verbose: Bool = true,
        worktree: ClaudeOptionalValue? = nil,
        outputFormat: ClaudeOutputFormat = .streamJSON,
        environment: [String: String] = [:],
        additionalFlags: [String] = [],
        enforceOAuthOnly: Bool = true,
        raiseFileDescriptorLimit: Bool = true,
        shellPath: String? = nil
    ) {
        self.executablePath = executablePath ?? ExecutableResolver.resolve("claude")
        self.workingDirectory = workingDirectory
        self.model = model
        self.fallbackModel = fallbackModel
        self.agent = agent
        self.agentsJSON = agentsJSON
        self.allowedTools = allowedTools
        self.disallowedTools = disallowedTools
        self.tools = tools
        self.maxTurns = maxTurns
        self.systemPrompt = systemPrompt
        self.appendSystemPrompt = appendSystemPrompt
        self.permissionMode = permissionMode
        self.dangerouslySkipPermissions = dangerouslySkipPermissions
        self.allowDangerouslySkipPermissions = allowDangerouslySkipPermissions
        self.bare = bare
        self.betas = betas
        self.brief = brief
        self.chrome = chrome
        self.continueLatestConversation = continueLatestConversation
        self.debugFilter = debugFilter
        self.debugFile = debugFile
        self.disableSlashCommands = disableSlashCommands
        self.effort = effort
        self.excludeDynamicSystemPromptSections = excludeDynamicSystemPromptSections
        self.fileSpecs = fileSpecs
        self.fromPR = fromPR
        self.ide = ide
        self.includeHookEvents = includeHookEvents
        self.includePartialMessages = includePartialMessages
        self.inputFormat = inputFormat
        self.jsonSchema = jsonSchema
        self.maxBudgetUSD = maxBudgetUSD
        self.additionalDirectories = additionalDirectories
        self.mcpConfigs = mcpConfigs
        self.mcpConfigPath = mcpConfigPath
        self.strictMCPConfig = strictMCPConfig
        self.sessionID = sessionID
        self.name = name
        self.forkSession = forkSession
        self.disableSessionPersistence = disableSessionPersistence
        self.pluginDirectories = pluginDirectories
        self.pluginURLs = pluginURLs
        self.remoteControl = remoteControl
        self.remoteControlSessionNamePrefix = remoteControlSessionNamePrefix
        self.replayUserMessages = replayUserMessages
        self.settingSources = settingSources
        self.settings = settings
        self.tmux = tmux
        self.verbose = verbose
        self.worktree = worktree
        self.outputFormat = outputFormat
        self.environment = environment
        self.additionalFlags = additionalFlags
        self.enforceOAuthOnly = enforceOAuthOnly
        self.raiseFileDescriptorLimit = raiseFileDescriptorLimit
        self.shellPath = shellPath ?? ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
    }

    public func arguments(prompt: String? = nil, resumeSessionID: String?) -> [String] {
        var args = ["-p"]
        if let prompt {
            args.append(prompt)
        }
        args += ["--output-format", outputFormat.rawValue]
        if verbose { args.append("--verbose") }
        if includePartialMessages { args.append("--include-partial-messages") }
        if includeHookEvents { args.append("--include-hook-events") }
        if dangerouslySkipPermissions { args.append("--dangerously-skip-permissions") }
        if allowDangerouslySkipPermissions { args.append("--allow-dangerously-skip-permissions") }
        if bare { args.append("--bare") }
        if brief { args.append("--brief") }
        if let chrome { args.append(chrome ? "--chrome" : "--no-chrome") }
        if continueLatestConversation { args.append("--continue") }
        if let debugFilter { args += ["--debug", debugFilter] }
        if let debugFile { args += ["--debug-file", debugFile.path] }
        if disableSlashCommands { args.append("--disable-slash-commands") }
        if let effort { args += ["--effort", effort.rawValue] }
        if excludeDynamicSystemPromptSections { args.append("--exclude-dynamic-system-prompt-sections") }
        appendOptionalFlag(fromPR, flag: "--from-pr", to: &args)
        if ide { args.append("--ide") }
        if let resumeSessionID { args += ["--resume", resumeSessionID] }
        if forkSession { args.append("--fork-session") }
        if let sessionID { args += ["--session-id", sessionID] }
        if let name { args += ["--name", name] }
        if disableSessionPersistence { args.append("--no-session-persistence") }
        if let model { args += ["--model", model] }
        if let fallbackModel { args += ["--fallback-model", fallbackModel] }
        if let agent { args += ["--agent", agent] }
        if let agentsJSON { args += ["--agents", agentsJSON] }
        for beta in betas { args += ["--betas", beta] }
        for fileSpec in fileSpecs { args += ["--file", fileSpec] }
        if !allowedTools.isEmpty { args += ["--allowedTools"] + allowedTools }
        if !disallowedTools.isEmpty { args += ["--disallowedTools"] + disallowedTools }
        if !tools.isEmpty { args += ["--tools"] + tools }
        if let maxTurns { args += ["--max-turns", String(maxTurns)] }
        if let systemPrompt { args += ["--system-prompt", systemPrompt] }
        if let appendSystemPrompt { args += ["--append-system-prompt", appendSystemPrompt] }
        if let permissionMode { args += ["--permission-mode", permissionMode] }
        if let inputFormat { args += ["--input-format", inputFormat.rawValue] }
        if let jsonSchema { args += ["--json-schema", jsonSchema] }
        if let maxBudgetUSD { args += ["--max-budget-usd", maxBudgetUSD] }
        if !additionalDirectories.isEmpty { args += ["--add-dir"] + additionalDirectories.map(\.path) }
        for config in mcpConfigs { args += ["--mcp-config", config] }
        if let mcpConfigPath { args += ["--mcp-config", mcpConfigPath.path] }
        if strictMCPConfig { args.append("--strict-mcp-config") }
        for directory in pluginDirectories { args += ["--plugin-dir", directory.path] }
        for url in pluginURLs { args += ["--plugin-url", url] }
        appendOptionalFlag(remoteControl, flag: "--remote-control", to: &args)
        if let remoteControlSessionNamePrefix {
            args += ["--remote-control-session-name-prefix", remoteControlSessionNamePrefix]
        }
        if replayUserMessages { args.append("--replay-user-messages") }
        if !settingSources.isEmpty { args += ["--setting-sources", settingSources.joined(separator: ",")] }
        if let settings { args += ["--settings", settings] }
        appendOptionalFlag(tmux, flag: "--tmux", to: &args)
        appendOptionalFlag(worktree, flag: "--worktree", to: &args)
        args += additionalFlags
        return args
    }

    public func shellCommand(prompt: String? = nil, resumeSessionID: String?) -> String {
        let escaped = arguments(prompt: prompt, resumeSessionID: resumeSessionID)
            .map(Self.shellEscape)
            .joined(separator: " ")
        var prefix: [String] = []
        if raiseFileDescriptorLimit {
            prefix.append("ulimit -n 2147483646 2>/dev/null")
        }
        var unsetKeys = ["CLAUDECODE", "CLAUDE_CODE_ENTRYPOINT"]
        if enforceOAuthOnly {
            unsetKeys += ["ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_BASE_URL"]
        }
        prefix.append("unset \(unsetKeys.joined(separator: " "))")
        return "\(prefix.joined(separator: "; ")); exec \(Self.shellEscape(executablePath)) \(escaped)"
    }

    private func appendOptionalFlag(_ value: ClaudeOptionalValue?, flag: String, to args: inout [String]) {
        guard let value else { return }
        args.append(flag)
        if case .value(let rawValue) = value {
            args.append(rawValue)
        }
    }

    private static func shellEscape(_ value: String) -> String {
        "'\(value.replacingOccurrences(of: "'", with: "'\\''"))'"
    }
}

public enum ClaudeInputFormat: String, Sendable, Equatable {
    case text
    case streamJSON = "stream-json"
}

public enum ClaudeOutputFormat: String, Sendable, Equatable {
    case text
    case json
    case streamJSON = "stream-json"
}

public enum ClaudeEffort: String, Sendable, Equatable {
    case low
    case medium
    case high
    case xhigh
    case max
}

public enum ClaudeOptionalValue: Sendable, Equatable {
    case flag
    case value(String)
}
