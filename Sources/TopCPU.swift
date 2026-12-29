import Foundation
import Darwin

/// The busiest programs, for the hover card and the menu. An app's helper processes are
/// added together. CPU is a share of the whole machine (all cores = 100%).
public enum TopCPU {
    public static let psArguments = ["-axo", "pid=,uid=,%cpu=,comm="]

    public struct Entry: Equatable {
        public let name: String
        public var percent: Double
        /// macOS itself or another user's process: listed, but never closed from here.
        public let isSystem: Bool
        /// Process IDs with the executable each one had when it was read.
        public var processes: [Int32: String]
    }

    public static func executablePath(_ pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }

    static func isSystemPath(_ path: String) -> Bool {
        // Bundled apps such as Music or Terminal are ordinary apps the user can quit.
        if path.contains("/System/Applications/") { return false }
        if path.hasPrefix("/usr/local/") { return false }
        // A path that could not be read is treated as system, so it is left alone.
        return !path.hasPrefix("/") || ["/System/", "/usr/", "/bin/", "/sbin/", "/Library/Apple/"]
            .contains { path.hasPrefix($0) }
    }

    public static func parse(psOutput: String, cores: Int, userID: uid_t, ownPID: Int32,
                             path: (Int32) -> String? = executablePath, limit: Int = 3) -> [Entry] {
        var groups: [String: Entry] = [:]
        for line in psOutput.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard parts.count == 4, let pid = Int32(parts[0]), let uid = uid_t(parts[1]),
                  let percent = Double(parts[2]), pid != ownPID else { continue }
            let command = String(parts[3])
            guard (command as NSString).lastPathComponent != "ps" else { continue } // the measuring command
            let executable = path(pid) ?? command
            // The outermost .app, so that helpers inside an app count as that app.
            let bundle = executable.range(of: ".app/").map { String(executable[..<$0.lowerBound]) + ".app" }
            let system = uid != userID || isSystemPath(executable)
            let key = "\(system) \(bundle ?? executable)"
            let name = bundle.map { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension }
                ?? (command as NSString).lastPathComponent
            var entry = groups[key] ?? Entry(name: name, percent: 0, isSystem: system, processes: [:])
            entry.percent += percent / Double(max(cores, 1))
            entry.processes[pid] = executable
            groups[key] = entry
        }
        return Array(groups.values.sorted { ($0.percent, $1.name) > ($1.percent, $0.name) }.prefix(limit))
    }

    /// The process IDs that still run the same program as when they were listed,
    /// so a reused process ID is never signalled.
    public static func stillRunning(_ entry: Entry) -> [Int32] {
        entry.processes.filter { executablePath($0.key) == $0.value }.map(\.key)
    }

    /// Asks each process to exit (SIGTERM). There is no forced kill.
    public static func terminate(_ entry: Entry) {
        guard !entry.isSystem else { return }
        for pid in stillRunning(entry) where pid > 1 { kill(pid, SIGTERM) }
    }
}
