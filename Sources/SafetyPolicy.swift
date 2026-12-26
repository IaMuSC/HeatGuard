import Foundation

public struct SampleCounters: Equatable {
    public var redCPU = 0
    public var yellowCPU = 0
    public var redTemperature = 0
    public var yellowTemperature = 0
    public var thermalPressure = 0

    public init() {}

    public mutating func reset() {
        self = SampleCounters()
    }
}

public enum CutoffReason: Equatable {
    case cpu
    case temperature
    case thermal
    case battery
    case unplugged
    case timer

    /// Stable key stored for "last stop"; localized only when shown.
    public var stopKey: String {
        switch self {
        case .cpu: return "reason.cpu"
        case .temperature: return "reason.temperature"
        case .thermal: return "reason.thermal"
        case .battery: return "reason.battery"
        case .unplugged: return "reason.unplugged"
        case .timer: return "reason.timer"
        }
    }

    public var localizedDescription: String { L(stopKey) }
}

public struct CutoffDecision: Equatable {
    public let alertLevel: AlertLevel
    public let reason: CutoffReason?

    public init(alertLevel: AlertLevel, reason: CutoffReason? = nil) {
        self.alertLevel = alertLevel
        self.reason = reason
    }

    public var shouldAutoOff: Bool { reason != nil }
}

public struct CutoffInput {
    public let cpuBusy: Double?
    public let temperatureC: Double?
    public let thermal: ThermalSeverity
    public let batteryPercent: Double?
    public let onAC: Bool
    public let now: Date
    public let enabledAt: Date?

    public init(cpuBusy: Double?,
                temperatureC: Double?,
                thermal: ThermalSeverity,
                batteryPercent: Double?,
                onAC: Bool,
                now: Date = Date(),
                enabledAt: Date? = nil) {
        self.cpuBusy = cpuBusy
        self.temperatureC = temperatureC
        self.thermal = thermal
        self.batteryPercent = batteryPercent
        self.onAC = onAC
        self.now = now
        self.enabledAt = enabledAt
    }
}

/// Pure cutoff evaluation. Sensor unavailability never counts as a safe
/// zero-degree/zero-percent reading; it simply cannot trigger that sensor.
public enum SafetyPolicy {
    public static func evaluate(input: CutoffInput,
                                settings: AppSettings,
                                counters: inout SampleCounters) -> CutoffDecision {
        let samples = max(1, settings.consecutiveSamples)

        if let busy = input.cpuBusy {
            // Load is not heat: builds and local models run the CPU hard while staying cool enough.
            // CPU load alone ends the session only when there is no temperature reading to go by.
            let loadCutoff = input.temperatureC == nil && busy >= Double(settings.redCPU)
            counters.redCPU = loadCutoff ? counters.redCPU + 1 : 0
            counters.yellowCPU = busy >= Double(settings.yellowCPU) ? counters.yellowCPU + 1 : 0
        } else {
            counters.redCPU = 0
            counters.yellowCPU = 0
        }

        if let temperature = input.temperatureC {
            counters.redTemperature = temperature >= Double(settings.redTemperature) ? counters.redTemperature + 1 : 0
            counters.yellowTemperature = temperature >= Double(settings.yellowTemperature) ? counters.yellowTemperature + 1 : 0
        } else {
            counters.redTemperature = 0
            counters.yellowTemperature = 0
        }

        counters.thermalPressure = input.thermal >= .fair ? counters.thermalPressure + 1 : 0

        if input.thermal >= .serious {
            return CutoffDecision(alertLevel: .red, reason: .thermal)
        }
        if counters.redCPU >= samples {
            return CutoffDecision(alertLevel: .red, reason: .cpu)
        }
        if counters.redTemperature >= samples {
            return CutoffDecision(alertLevel: .red, reason: .temperature)
        }
        if settings.turnOffWhenUnplugged && !input.onAC {
            return CutoffDecision(alertLevel: .red, reason: .unplugged)
        }
        if settings.batteryCutoffEnabled,
           !input.onAC,
           let battery = input.batteryPercent,
           battery <= Double(settings.batteryCutoffPercent) {
            return CutoffDecision(alertLevel: .red, reason: .battery)
        }
        if let enabledAt = input.enabledAt,
           settings.autoOffMinutes > 0,
           input.now.timeIntervalSince(enabledAt) >= Double(settings.autoOffMinutes * 60) {
            return CutoffDecision(alertLevel: .red, reason: .timer)
        }

        let warning = input.thermal == .fair
            || counters.yellowCPU >= samples
            || counters.yellowTemperature >= samples
        return CutoffDecision(alertLevel: warning ? .yellow : .normal)
    }

    public static func remainingSeconds(now: Date,
                                        enabledAt: Date?,
                                        settings: AppSettings) -> Int? {
        guard settings.autoOffMinutes > 0, let enabledAt else { return nil }
        let elapsed = now.timeIntervalSince(enabledAt)
        return max(0, Int(ceil(Double(settings.autoOffMinutes * 60) - elapsed)))
    }
}
