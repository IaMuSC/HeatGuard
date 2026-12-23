import Foundation
import Darwin

public struct OwnershipRecord: Codable, Equatable {
    public let pid: Int32
    public let processStartTime: TimeInterval
    public let enabledAt: Date

    public init(pid: Int32, processStartTime: TimeInterval, enabledAt: Date) {
        self.pid = pid
        self.processStartTime = processStartTime
        self.enabledAt = enabledAt
    }
}

public enum OwnershipStoreError: Error, LocalizedError {
    case unknownProcessStartTime

    public var errorDescription: String? {
        switch self {
        case .unknownProcessStartTime: return L("error.processStartTime")
        }
    }
}

/// Stores only HeatGuard's own ownership record. The presence of this file
/// does not mean HeatGuard should disable a state owned by another process.
public struct OwnershipStore {
    private static let processStartTimeTolerance: TimeInterval = 0.001

    public let fileURL: URL

    public init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? FileManager.default
            .homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/HeatGuard/state.json")
    }

    public func load() -> OwnershipRecord? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(OwnershipRecord.self, from: data)
    }

    public func save(_ record: OwnershipRecord) throws {
        // A zero start time can never match a live process (see sameStartTime), so
        // such a record would be unclaimable later. Refuse to write it.
        guard record.processStartTime > 0 else { throw OwnershipStoreError.unknownProcessStartTime }
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory,
                                                withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(record)
        try data.write(to: fileURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    public func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }

    public func currentRecord(enabledAt: Date = Date()) -> OwnershipRecord {
        let pid = ProcessInfo.processInfo.processIdentifier
        return OwnershipRecord(pid: pid,
                               processStartTime: Self.processStartTime(pid: pid) ?? 0,
                               enabledAt: enabledAt)
    }

    public func isCurrentProcess(_ record: OwnershipRecord) -> Bool {
        record.pid == ProcessInfo.processInfo.processIdentifier
            && Self.sameStartTime(record.processStartTime,
                                  Self.processStartTime(pid: record.pid))
    }

    /// A stale record means the recorded process is gone or its PID was
    /// reused. Start-time comparison protects against PID reuse.
    public func isStale(_ record: OwnershipRecord) -> Bool {
        if !Self.processIsAlive(record.pid) {
            return true
        }
        // Records from older builds may carry no start time. They cannot be matched to a
        // process, so they count as stale (the user decides) instead of blocking every launch.
        guard record.processStartTime > 0 else { return true }
        if let observed = Self.processStartTime(pid: record.pid),
           abs(observed - record.processStartTime) > Self.processStartTimeTolerance {
            return true
        }
        return false
    }

    public static func processIsAlive(_ pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        if kill(pid, 0) == 0 { return true }
        return errno == EPERM
    }

    public static func processStartTime(pid: Int32) -> TimeInterval? {
        guard pid > 0 else { return nil }
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        let result = mib.withUnsafeMutableBufferPointer { buffer in
            sysctl(buffer.baseAddress, 4, &info, &size, nil, 0)
        }
        guard result == 0 else { return nil }
        let time = info.kp_proc.p_starttime
        return TimeInterval(time.tv_sec) + TimeInterval(time.tv_usec) / 1_000_000
    }

    private static func sameStartTime(_ expected: TimeInterval, _ observed: TimeInterval?) -> Bool {
        guard let observed, expected > 0, observed > 0 else { return false }
        return abs(expected - observed) <= processStartTimeTolerance
    }
}
