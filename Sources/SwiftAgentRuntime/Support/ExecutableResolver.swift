import Foundation

enum ExecutableResolver {

    static func resolve(_ name: String, candidates: [String] = []) -> String {
        let explicitCandidates = candidates.filter { !$0.isEmpty }
        for path in explicitCandidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }

        let searchPaths = [
            "\(NSHomeDirectory())/.local/bin/\(name)",
            "\(NSHomeDirectory())/.codex/bin/\(name)",
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
            "/usr/bin/\(name)",
            "/bin/\(name)",
        ]
        for path in searchPaths where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        return name
    }
}
