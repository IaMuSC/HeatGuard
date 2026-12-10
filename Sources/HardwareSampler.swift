import Foundation
import IOKit.ps

/// Combines the optional native metrics sources into the pure safety sample.
/// AppDelegate calls this from its worker queue only.
final class HardwareSampler {
    private let cpu = HostCPUSampler()

    func sample() -> SafetySample {
        let power = readBattery()
        return SafetySample(cpuPercent: cpu.busyPercent().map { Int($0.rounded()) },
                            temperatureC: readTemperatureC(),
                            thermal: readThermalLevel(),
                            batteryPercent: power.percent,
                            isOnBattery: power.isOnBattery)
    }

    private func readBattery() -> (percent: Int?, isOnBattery: Bool?) {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as? [CFTypeRef] ?? []
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source).takeUnretainedValue() as? [String: Any],
                  let type = description["Type"] as? String,
                  type.contains("Battery") else { continue }
            let state = description[kIOPSPowerSourceStateKey as String] as? String ?? ""
            let onBattery = state == (kIOPSBatteryPowerValue as String)
            guard let current = description[kIOPSCurrentCapacityKey as String] as? NSNumber,
                  let maximum = description[kIOPSMaxCapacityKey as String] as? NSNumber,
                  maximum.doubleValue > 0 else { return (nil, onBattery) }
            let percent = Int((current.doubleValue * 100 / maximum.doubleValue).rounded())
            return (max(0, min(100, percent)), onBattery)
        }
        return (nil, nil)
    }

    private func readThermalLevel() -> ThermalLevel {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return .nominal
        case .fair: return .fair
        case .serious: return .serious
        case .critical: return .critical
        @unknown default: return .unknown
        }
    }

    private func readTemperatureC() -> Double? {
        #if arch(arm64)
        let semaphore = DispatchSemaphore(value: 0)
        var temperature: Double?
        MacmonTemperature.sample { value in
            temperature = value
            semaphore.signal()
        }
        guard semaphore.wait(timeout: .now() + 8.5) == .success else { return nil }
        return temperature
        #else
        return nil
        #endif
    }
}
