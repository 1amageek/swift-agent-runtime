import Foundation
import SwiftAgentRuntime
import Testing

struct TemporaryRuntimeDirectory {

    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("SwiftAgentRuntimeTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func file(_ name: String) -> URL {
        url.appendingPathComponent(name)
    }

    func writeExecutable(name: String, contents: String) throws -> URL {
        let executable = file(name)
        try Data(contents.utf8).write(to: executable, options: [.atomic])
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: executable.path
        )
        return executable
    }

    func stringContents(of name: String) throws -> String {
        let data = try Data(contentsOf: file(name))
        return String(data: data, encoding: .utf8) ?? ""
    }

    func cleanup() {
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            Issue.record("Failed to clean temporary runtime directory: \(error)")
        }
    }
}

func collectEvents(from stream: AsyncThrowingStream<AgentTurnEvent, Error>) async throws -> [AgentTurnEvent] {
    var events: [AgentTurnEvent] = []
    for try await event in stream {
        events.append(event)
    }
    return events
}

func drainCancelledStream(_ iterator: inout AsyncThrowingStream<AgentTurnEvent, Error>.Iterator) async {
    do {
        while try await iterator.next() != nil {}
    } catch {
        // A terminated process may surface its exit status while the stream is closing.
    }
}

func waitForFile(_ url: URL, timeout: Duration = .seconds(2)) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while clock.now < deadline {
        if FileManager.default.fileExists(atPath: url.path) {
            return true
        }
        do {
            try await Task.sleep(for: .milliseconds(25))
        } catch {
            return false
        }
    }
    return FileManager.default.fileExists(atPath: url.path)
}
