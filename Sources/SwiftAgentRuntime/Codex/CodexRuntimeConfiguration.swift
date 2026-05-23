import Foundation

public struct CodexRuntimeConfiguration: Sendable, Equatable {

    public var executablePath: String
    public var workingDirectory: URL?
    public var model: String?
    public var useOpenSourceProvider: Bool
    public var localProvider: CodexLocalProvider?
    public var sandbox: CodexSandbox
    public var askForApproval: CodexApprovalPolicy?
    public var bypassApprovalsAndSandbox: Bool
    public var skipGitRepositoryCheck: Bool
    public var ephemeral: Bool
    public var ignoreUserConfig: Bool
    public var ignoreRules: Bool
    public var profile: String?
    public var profileV2: String?
    public var color: CodexColor?
    public var images: [URL]
    public var additionalDirectories: [URL]
    public var outputSchema: URL?
    public var outputLastMessage: URL?
    public var resumeLast: Bool
    public var includeAllResumeSessions: Bool
    public var strictConfig: Bool
    public var bypassHookTrust: Bool
    public var configOverrides: [String]
    public var enabledFeatures: [String]
    public var disabledFeatures: [String]
    public var environment: [String: String]
    public var additionalFlags: [String]

    public init(
        executablePath: String? = nil,
        workingDirectory: URL? = nil,
        model: String? = "gpt-5.4",
        useOpenSourceProvider: Bool = false,
        localProvider: CodexLocalProvider? = nil,
        sandbox: CodexSandbox = .dangerFullAccess,
        askForApproval: CodexApprovalPolicy? = nil,
        bypassApprovalsAndSandbox: Bool = true,
        skipGitRepositoryCheck: Bool = true,
        ephemeral: Bool = false,
        ignoreUserConfig: Bool = false,
        ignoreRules: Bool = false,
        profile: String? = nil,
        profileV2: String? = nil,
        color: CodexColor? = nil,
        images: [URL] = [],
        additionalDirectories: [URL] = [],
        outputSchema: URL? = nil,
        outputLastMessage: URL? = nil,
        resumeLast: Bool = false,
        includeAllResumeSessions: Bool = false,
        strictConfig: Bool = false,
        bypassHookTrust: Bool = false,
        configOverrides: [String] = [],
        enabledFeatures: [String] = [],
        disabledFeatures: [String] = [],
        environment: [String: String] = [:],
        additionalFlags: [String] = []
    ) {
        self.executablePath = executablePath ?? ExecutableResolver.resolve("codex")
        self.workingDirectory = workingDirectory
        self.model = model
        self.useOpenSourceProvider = useOpenSourceProvider
        self.localProvider = localProvider
        self.sandbox = sandbox
        self.askForApproval = askForApproval
        self.bypassApprovalsAndSandbox = bypassApprovalsAndSandbox
        self.skipGitRepositoryCheck = skipGitRepositoryCheck
        self.ephemeral = ephemeral
        self.ignoreUserConfig = ignoreUserConfig
        self.ignoreRules = ignoreRules
        self.profile = profile
        self.profileV2 = profileV2
        self.color = color
        self.images = images
        self.additionalDirectories = additionalDirectories
        self.outputSchema = outputSchema
        self.outputLastMessage = outputLastMessage
        self.resumeLast = resumeLast
        self.includeAllResumeSessions = includeAllResumeSessions
        self.strictConfig = strictConfig
        self.bypassHookTrust = bypassHookTrust
        self.configOverrides = configOverrides
        self.enabledFeatures = enabledFeatures
        self.disabledFeatures = disabledFeatures
        self.environment = environment
        self.additionalFlags = additionalFlags
    }

    public func arguments(resumeThreadID: String?) -> [String] {
        var args: [String] = []
        if let askForApproval {
            args += ["--ask-for-approval", askForApproval.rawValue]
        }
        args.append("exec")
        if let resumeThreadID {
            args.append("resume")
            appendOptions(to: &args, mode: .resume)
            args.append(resumeThreadID)
            args.append("-")
        } else if resumeLast {
            args.append("resume")
            appendOptions(to: &args, mode: .resume)
            args.append("--last")
            args.append("-")
        } else {
            appendOptions(to: &args, mode: .exec)
            args.append("-")
        }
        return args
    }

    private enum CommandMode {
        case exec
        case resume
    }

    private func appendOptions(to args: inout [String], mode: CommandMode) {
        args.append("--json")
        for override in configOverrides {
            args += ["--config", override]
        }
        if strictConfig {
            args.append("--strict-config")
        }
        for feature in enabledFeatures {
            args += ["--enable", feature]
        }
        for feature in disabledFeatures {
            args += ["--disable", feature]
        }
        if let model {
            args += ["--model", model]
        }
        if useOpenSourceProvider, mode == .exec {
            args.append("--oss")
        }
        if let localProvider, mode == .exec {
            args += ["--local-provider", localProvider.rawValue]
        }
        if bypassApprovalsAndSandbox {
            args.append("--dangerously-bypass-approvals-and-sandbox")
        } else if mode == .exec {
            args += ["--sandbox", sandbox.rawValue]
        }
        if bypassHookTrust {
            args.append("--dangerously-bypass-hook-trust")
        }
        if skipGitRepositoryCheck {
            args.append("--skip-git-repo-check")
        }
        if ephemeral {
            args.append("--ephemeral")
        }
        if ignoreUserConfig {
            args.append("--ignore-user-config")
        }
        if ignoreRules {
            args.append("--ignore-rules")
        }
        if let profile, mode == .exec {
            args += ["--profile", profile]
        }
        if let profileV2, mode == .exec {
            args += ["--profile-v2", profileV2]
        }
        if let color, mode == .exec {
            args += ["--color", color.rawValue]
        }
        if includeAllResumeSessions, mode == .resume {
            args.append("--all")
        }
        for image in images {
            args += ["--image", image.path]
        }
        if mode == .exec {
            for directory in additionalDirectories {
                args += ["--add-dir", directory.path]
            }
        }
        if let outputSchema {
            args += ["--output-schema", outputSchema.path]
        }
        if let outputLastMessage {
            args += ["--output-last-message", outputLastMessage.path]
        }
        args += additionalFlags
        if let workingDirectory, mode == .exec {
            args += ["--cd", workingDirectory.path]
        }
    }
}

public enum CodexSandbox: String, Sendable, Equatable {
    case readOnly = "read-only"
    case workspaceWrite = "workspace-write"
    case dangerFullAccess = "danger-full-access"
}

public enum CodexApprovalPolicy: String, Sendable, Equatable {
    case untrusted
    case onFailure = "on-failure"
    case onRequest = "on-request"
    case never
}

public enum CodexLocalProvider: String, Sendable, Equatable {
    case lmstudio
    case ollama
}

public enum CodexColor: String, Sendable, Equatable {
    case always
    case never
    case auto
}
