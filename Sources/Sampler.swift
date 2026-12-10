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
    public static func path() -> String? {
        #if !arch(arm64)
        return nil
        #else
        if let bundled = Bundle.main.path(forResource: "macmon", ofType: nil),
           FileManager.default.isExecutableFile(atPath: bundled) {
            return bundled
        }
        for candidate in ["/opt/homebrew/bin/macmon", "/usr/local/bin/macmon"] {
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
        #endif
    }

    public static func sample(completion: @escaping (Double?) -> Void) {
        guard let path = path() else {
            completion(nil)
            return
        }
        ProcessRunner.run(path, ["pipe", "-s", "1", "-i", "1000"], timeout: 8) { result in
            guard let result, result.status == 0,
                  let line = result.stdout.split(whereSeparator: \.isNewline).first,
                  let data = line.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let temperature = object["temp"] as? [String: Any] else {
                completion(nil)
                return
            }
            let value = temperature["cpu_temp_avg"]
            if let value = value as? NSNumber {
                let degrees = value.doubleValue
                completion(degrees.isFinite ? degrees : nil)
            } else {
                completion(nil)
            }
        }
    }
}
