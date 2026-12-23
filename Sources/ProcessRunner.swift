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

    /// The result is delivered exactly once. On timeout the child is terminated and
    /// the caller is answered at once, without waiting for the pipes to close: a
    /// grandchild that inherited them (and keeps running) cannot hold up the reply.
    public static func run(_ path: String,
                           _ arguments: [String],
                           timeout: TimeInterval = 5,
                           completion: @escaping (ProcessResult?) -> Void) {
        let started = Date()
        trace("start \(path) \(arguments.joined(separator: " "))")
        let call = CapturedCall(path: path, arguments: arguments, timeout: timeout) { result in
            if let result {
                trace(String(format: "end %@ status=%d %.3fs", path, result.status,
                             Date().timeIntervalSince(started)))
            }
            completion(result)
        }
        call.start()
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

/// Owns one finite child whose output is collected with readability handlers
/// instead of blocking reader threads. All state changes run on a private queue;
/// the reply is sent once, either when the child has exited and both pipes reached
/// EOF, or when the timeout fires, whichever comes first.
private final class CapturedCall {
    private let queue = DispatchQueue(label: "com.heatguard.captured-call")
    private let path: String
    private let arguments: [String]
    private let timeout: TimeInterval
    private let completion: (ProcessResult?) -> Void
    private let outputPipe = Pipe()
    private let errorPipe = Pipe()
    private var process: Process?
    private var output = Data()
    private var errors = Data()
    private var outputEOF = false
    private var errorEOF = false
    private var exitStatus: Int32?
    private var finished = false

    init(path: String, arguments: [String], timeout: TimeInterval,
         completion: @escaping (ProcessResult?) -> Void) {
        self.path = path
        self.arguments = arguments
        self.timeout = timeout
        self.completion = completion
    }

    func start() {
        queue.async { [self] in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            process.standardOutput = outputPipe
            process.standardError = errorPipe
            self.process = process

            outputPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                self.queue.async { self.receive(data, isError: false) }
            }
            errorPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                self.queue.async { self.receive(data, isError: true) }
            }
            process.terminationHandler = { exitedProcess in
                let status = exitedProcess.terminationStatus
                self.queue.async { self.exited(status) }
            }

            queue.asyncAfter(deadline: .now() + timeout) { [self] in
                guard !finished else { return }
                process.terminate()
                finish(nil)
            }

            do {
                try process.run()
            } catch {
                finish(nil)
            }
        }
    }

    private func receive(_ data: Data, isError: Bool) {
        guard !finished else { return }
        if data.isEmpty {
            if isError { errorEOF = true } else { outputEOF = true }
        } else if isError {
            errors.append(data)
        } else {
            output.append(data)
        }
        completeIfDone()
    }

    private func exited(_ status: Int32) {
        guard !finished else { return }
        exitStatus = status
        completeIfDone()
    }

    private func completeIfDone() {
        guard let status = exitStatus, outputEOF, errorEOF else { return }
        finish(ProcessResult(status: status,
                             stdout: String(decoding: output, as: UTF8.self),
                             stderr: String(decoding: errors, as: UTF8.self)))
    }

    private func finish(_ result: ProcessResult?) {
        guard !finished else { return }
        finished = true
        outputPipe.fileHandleForReading.readabilityHandler = nil
        errorPipe.fileHandleForReading.readabilityHandler = nil
        try? outputPipe.fileHandleForReading.close()
        try? errorPipe.fileHandleForReading.close()
        process?.terminationHandler = nil
        process = nil
        DispatchQueue.global(qos: .utility).async { [completion] in
            completion(result)
        }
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
