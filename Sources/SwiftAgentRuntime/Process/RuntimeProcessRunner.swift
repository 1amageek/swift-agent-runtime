import Foundation

actor RuntimeProcessRunner {

    private struct ActiveRun {
        var id: UUID
        var process: Process
    }

    private var activeRun: ActiveRun?

    func run(
        id runID: UUID,
        executablePath: String,
        arguments: [String],
        standardInput: String?,
        workingDirectory: URL?,
        environment: [String: String],
        onOutputLine: @escaping @Sendable (RuntimeOutputLine) -> Void
    ) async throws {
        guard activeRun == nil else {
            throw AgentRuntimeProcessError.alreadyRunning
        }

        let process = Process()
        activeRun = ActiveRun(id: runID, process: process)
        defer {
            if activeRun?.id == runID {
                activeRun = nil
            }
        }

        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        process.standardInput = standardInput == nil ? FileHandle.nullDevice : Pipe()
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        if let workingDirectory {
            process.currentDirectoryURL = workingDirectory
        }

        var processEnvironment = ProcessInfo.processInfo.environment
        for (key, value) in environment {
            processEnvironment[key] = value
        }
        process.environment = processEnvironment

        guard let stdout = process.standardOutput as? Pipe,
              let stderr = process.standardError as? Pipe else {
            throw AgentRuntimeProcessError.invalidPipes
        }

        do {
            try process.run()
        } catch {
            throw AgentRuntimeProcessError.launchFailed(String(describing: error))
        }

        if let standardInput, let stdin = process.standardInput as? Pipe {
            do {
                try stdin.fileHandleForWriting.write(contentsOf: Data(standardInput.utf8))
                try stdin.fileHandleForWriting.close()
            } catch {
                process.terminate()
                throw error
            }
        }

        let stdoutTask = Task {
            for try await line in stdout.fileHandleForReading.runtimeLines {
                onOutputLine(RuntimeOutputLine(stream: .standardOutput, text: line))
            }
        }
        let stderrTask = Task {
            for try await line in stderr.fileHandleForReading.runtimeLines {
                onOutputLine(RuntimeOutputLine(stream: .standardError, text: line))
            }
        }

        await Task.detached {
            process.waitUntilExit()
        }.value
        _ = await stdoutTask.result
        _ = await stderrTask.result
        let status = process.terminationStatus
        if status != 0 {
            throw AgentRuntimeProcessError.processExited(status)
        }
    }

    func lines(
        executablePath: String,
        arguments: [String],
        standardInput: String?,
        workingDirectory: URL?,
        environment: [String: String]
    ) -> AsyncThrowingStream<RuntimeOutputLine, Error> {
        AsyncThrowingStream { continuation in
            let runID = UUID()
            let task = Task {
                do {
                    try await run(
                        id: runID,
                        executablePath: executablePath,
                        arguments: arguments,
                        standardInput: standardInput,
                        workingDirectory: workingDirectory,
                        environment: environment,
                        onOutputLine: { line in
                            continuation.yield(line)
                        }
                    )
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
                Task {
                    await self.cancel(runID: runID)
                }
            }
        }
    }

    private func cancel(runID: UUID) {
        guard activeRun?.id == runID else {
            return
        }
        activeRun?.process.terminate()
    }

    func cancel() {
        guard let activeRun else {
            return
        }
        activeRun.process.terminate()
    }
}

public enum AgentRuntimeProcessError: Error, Equatable, Sendable {
    case invalidPipes
    case launchFailed(String)
    case processExited(Int32)
    case alreadyRunning
}

public struct RuntimeOutputLine: Sendable, Hashable {

    public var stream: RuntimeOutputStream
    public var text: String

    public init(stream: RuntimeOutputStream, text: String) {
        self.stream = stream
        self.text = text
    }
}

public enum RuntimeOutputStream: String, Sendable, Hashable {
    case standardOutput
    case standardError
}
