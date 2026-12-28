import Foundation
import Darwin

public protocol CPUSampling: AnyObject {
    func busyPercent() -> Double?
    func reset()
}

private struct CPUTicks {
    let user: UInt64
    let system: UInt64
    let idle: UInt64
    let nice: UInt64

    var total: UInt64 { user &+ system &+ idle &+ nice }
}

/// Uses host CPU counters and the interval between calls, rather than parsing top.
public final class HostCPUSampler: CPUSampling {
    private let lock = NSLock()
    private var previous: CPUTicks?

    public init() {}

    public func reset() {
        lock.lock()
        previous = nil
        lock.unlock()
    }

    public func busyPercent() -> Double? {
        guard let current = hostTicks() else { return nil }
        lock.lock()
        let old = previous
        previous = current
        lock.unlock()

        guard let old else { return nil }
        let total = Double(current.total &- old.total)
        guard total > 0 else { return nil }
        let idle = Double(current.idle &- old.idle)
        return max(0, min(100, (1 - idle / total) * 100))
    }

    private func hostTicks() -> CPUTicks? {
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        var info = host_cpu_load_info_data_t()
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, rebound, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        return CPUTicks(user: UInt64(info.cpu_ticks.0),
                        system: UInt64(info.cpu_ticks.1),
                        idle: UInt64(info.cpu_ticks.2),
                        nice: UInt64(info.cpu_ticks.3))
    }
}

public final class FixedCPUSampler: CPUSampling {
    private let lock = NSLock()
    public var value: Double?

    public init(_ value: Double? = nil) {
        self.value = value
    }

    public func reset() {}

    public func busyPercent() -> Double? {
        lock.lock()
        let result = value
        lock.unlock()
        return result
    }
}

/// macmon is optional and is never required to run HeatGuard. A failed or
/// absent source returns nil; nil is not a temperature of zero.
public enum MacmonTemperature {
    /// Resolved once: probing the bundle and Homebrew paths on every sample
    /// repeated the same filesystem work for an answer that cannot change while
    /// the process is running.
    private static let resolvedPath: String?? = {
        #if !arch(arm64)
        return .some(nil)
        #else
        if let bundled = Bundle.main.path(forResource: "macmon", ofType: nil),
           FileManager.default.isExecutableFile(atPath: bundled) {
            return .some(bundled)
        }
        for candidate in ["/opt/homebrew/bin/macmon", "/usr/local/bin/macmon"] {
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return .some(candidate)
            }
        }
        return .some(nil)
        #endif
    }()

    public static func path() -> String? { resolvedPath ?? nil }

    public static func sample(completion: @escaping (Double?) -> Void) {
        guard let path = path() else {
            completion(nil)
            return
        }
        // `-s 1` asks macmon for exactly one sample, so the helper exits on its own
        // after roughly one interval. Reading the first line directly also means
        // a helper that streams forever (or hangs) is stopped instead of held
        // open until the timeout, and removes the two pipe-reader blocks that
        // ProcessRunner.run would otherwise start on every sample.
        ProcessRunner.firstLine(path, ["pipe", "-s", "1", "-i", "1000"], timeout: 6) { line in
            completion(line.flatMap(parseTemperature))
        }
    }

    public static func parseTemperature(_ line: String) -> Double? {
        guard let data = line.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let temperature = object["temp"] as? [String: Any],
              let value = temperature["cpu_temp_avg"] as? NSNumber else {
            return nil
        }
        let degrees = value.doubleValue
        return degrees.isFinite ? degrees : nil
    }
}

/// The busiest processes, for the hover card. CPU is a share of the whole machine
/// (all cores = 100%), so it can be compared with the overall CPU load.
public enum TopCPU {
    public struct Entry: Equatable {
        public let name: String
        public let percent: Double
    }

    /// Parses `ps -axro %cpu=,comm=`, which is already sorted by CPU.
    public static func parse(psOutput: String, cores: Int, limit: Int = 3) -> [Entry] {
        var entries: [Entry] = []
        for line in psOutput.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            guard parts.count == 2, let percent = Double(parts[0]) else { continue }
            let name = (String(parts[1]) as NSString).lastPathComponent
            guard name != "ps" else { continue } // the measuring command itself
            entries.append(Entry(name: name, percent: percent / Double(max(cores, 1))))
            if entries.count == limit { break }
        }
        return entries
    }
}
