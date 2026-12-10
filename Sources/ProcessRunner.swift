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
    /// Set HG_TRACE_CHILDREN=1 in the app's environment to log every helper
    /// invocation (start time, command, duration) to stderr. Useful when
    /// measuring how many subprocesses a launch or a sampling interval costs.
    static func trace(_ message: String) {
        guard ProcessInfo.processInfo.environment["HG_TRACE_CHILDREN"] != nil else { return }
        let line = Data("[child \(String(format: "%.3f", Date().timeIntervalSince1970))] \(message)\n".utf8)
        FileHandle.standardError.write(line)
    }

    public static func run(_ path: String,
                           _ arguments: [String],
                           timeout: TimeInterval = 5,
                           completion: @escaping (ProcessResult?) -> Void) {
        let started = Date()
        trace("start \(path) \(arguments.joined(separator: " "))")
        DispatchQueue.global(qos: .utility).async {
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
            DispatchQueue.global(qos: .utility).async {
                let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
                lock.lock()
                output = data
                lock.unlock()
                group.leave()
            }
            group.enter()
            DispatchQueue.global(qos: .utility).async {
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
            trace(String(format: "end %@ status=%d %.3fs", path, process.terminationStatus,
                         Date().timeIntervalSince(started)))
            completion(ProcessResult(status: process.terminationStatus,
                                     stdout: stdout,
                                     stderr: stderr))
        }
    }

    /// Runs a helper that streams JSON lines forever, such as `macmon pipe`.
    ///
    /// HeatGuard only needs one reading, so the child is terminated as soon as
    /// the first complete line arrives. Without this, a streaming helper would
    /// keep sampling hardware until the timeout and spend most of every sampling
    /// interval running for nothing.
    ///
    /// Completion is called exactly once, never on the main thread.
    public static func firstLine(_ path: String,
                                 _ arguments: [String],
                                 timeout: TimeInterval = 5,
                                 completion: @escaping (String?) -> Void) {
        let session = FirstLineSession(timeout: timeout, completion: completion)
        trace("start \(path) \(arguments.joined(separator: " "))")
        session.start(path, arguments)
    }
}

/// Owns one streaming child. All state transitions are serialized on a private
/// queue so the readability handler, termination handler, and timeout cannot
/// complete the request twice.
private final class FirstLineSession {
    private let queue = DispatchQueue(label: "com.heatguard.first-line")
    private let completion: (String?) -> Void
    private let timeout: TimeInterval
    private let startedAt = Date()
    private var process: Process?
    private var buffer = Data()
    private var finished = false
    private var timeoutItem: DispatchWorkItem?

    init(timeout: TimeInterval, completion: @escaping (String?) -> Void) {
        self.timeout = timeout
        self.completion = completion
    }

    func start(_ path: String, _ arguments: [String]) {
        queue.async { [self] in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            let pipe = Pipe()
            process.standardOutput = pipe
            // The caller only wants stdout; /dev/null keeps a second pipe and
            // reader thread out of every sampling interval.
            process.standardError = FileHandle.nullDevice
            self.process = process

            pipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                self.queue.async { self.append(data) }
            }
            process.terminationHandler = { _ in
                self.queue.async { self.terminate(withLine: false) }
            }

            let item = DispatchWorkItem { [weak self] in
                self?.queue.async { self?.terminate(withLine: false) }
            }
            timeoutItem = item
            queue.asyncAfter(deadline: .now() + timeout, execute: item)

            do {
                try process.run()
            } catch {
                finish(nil)
            }
        }
    }

    private func append(_ data: Data) {
        guard !finished else { return }
        if data.isEmpty {
            terminate(withLine: true)
            return
        }
        buffer.append(data)
        guard let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) else {
            // Bound the buffer so a helper that never emits a newline cannot
            // grow memory for the whole timeout.
            if buffer.count > 1_048_576 { terminate(withLine: false) }
            return
        }
        let line = String(decoding: buffer[..<newline], as: UTF8.self)
        finish(line)
    }

    private func terminate(withLine: Bool) {
        guard !finished else { return }
        let line: String?
        if withLine, let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
            line = String(decoding: buffer[..<newline], as: UTF8.self)
        } else {
            line = nil
        }
        finish(line)
    }

    private func finish(_ line: String?) {
        guard !finished else { return }
        finished = true
        timeoutItem?.cancel()
        timeoutItem = nil
        if let process {
            if let pipe = process.standardOutput as? Pipe {
                pipe.fileHandleForReading.readabilityHandler = nil
            }
            process.terminationHandler = nil
            if process.isRunning { process.terminate() }
        }
        process = nil
        buffer.removeAll()
        ProcessRunner.trace(String(format: "end first-line %.3fs line=%d",
                                   Date().timeIntervalSince(startedAt), line == nil ? 0 : 1))
        // Hop off the private queue so callers can synchronously start another
        // request from inside their completion handler.
        DispatchQueue.global(qos: .utility).async { [completion] in
            completion(line)
        }
    }
}
