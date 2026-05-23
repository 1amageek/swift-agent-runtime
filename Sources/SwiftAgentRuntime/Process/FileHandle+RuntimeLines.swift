import Foundation

extension FileHandle {

    var runtimeLines: AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task.detached { [self] in
                var buffer = Data()
                let newline = UInt8(ascii: "\n")

                while !Task.isCancelled {
                    let chunk = availableData
                    if chunk.isEmpty {
                        if !buffer.isEmpty, let line = String(data: buffer, encoding: .utf8) {
                            continuation.yield(line)
                        }
                        break
                    }

                    buffer.append(chunk)

                    while let range = buffer.firstIndex(of: newline) {
                        let lineData = buffer[buffer.startIndex..<range]
                        buffer = Data(buffer[buffer.index(after: range)...])
                        if let line = String(data: lineData, encoding: .utf8) {
                            continuation.yield(line)
                        }
                    }
                }

                continuation.finish()
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
}
