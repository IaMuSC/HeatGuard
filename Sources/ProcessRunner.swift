import Foundation

public struct ProcessResult {
    public let status: Int32
    public let stdout: String
    public let stderr: String

    public init(status: Int32, stdout: String, stderr: String) {
        self.status = status
        self.stdout = stdout
        self.stderr = stderr
    }
}

/// Runs short-lived helper processes without blocking the main thread.
/// stdout and stderr are consumed concurrently so a verbose child cannot
/// deadlock by filling one of the pipes.
public enum ProcessRunner {
    public static func run(_ path: String,
                           _ arguments: [String],
                           timeout: TimeInterval = 5,
                           completion: @escaping (ProcessResult?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments

            let outputPipe = Pipe()
            let errorPipe = Pipe()
            process.standardOutput = outputPipe
            process.standardError = errorPipe

            let group = DispatchGroup()
            let lock = NSLock()
            var output = Data()
            var errors = Data()

            group.enter()
            process.terminationHandler = { _ in group.leave() }

            do {
                try process.run()
            } catch {
                group.leave()
                completion(nil)
                return
            }

            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
                lock.lock()
                output = data
                lock.unlock()
                group.leave()
            }
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
                lock.lock()
                errors = data
                lock.unlock()
                group.leave()
            }

            if group.wait(timeout: .now() + timeout) == .timedOut {
                process.terminate()
                _ = group.wait(timeout: .now() + 1.5)
                completion(nil)
                return
            }

            lock.lock()
            let stdout = String(decoding: output, as: UTF8.self)
            let stderr = String(decoding: errors, as: UTF8.self)
            lock.unlock()
            completion(ProcessResult(status: process.terminationStatus,
                                     stdout: stdout,
                                     stderr: stderr))
        }
    }
}