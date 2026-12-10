import Foundation

enum ThermalLevel: Int, Equatable {
    case nominal = 0
    case fair = 1
    case serious = 2
    case critical = 3
    case unknown = 4
}

struct SafetySample: Equatable {
    var cpuPercent: Int?
    var temperatureC: Double?
    var thermal: ThermalLevel
    var batteryPercent: Int?
    var isOnBattery: Bool?
}

struct EvaluatorCounters: Equatable {
    var yellowCPU = 0
    var redCPU = 0
    var yellowTemperature = 0
    var redTemperature = 0
}

enum SafetyReason: String, Equatable {
    case cpu
    case temperature
    case thermal
    case battery
    case unplugged
    case timer
}

struct SafetyDecision: Equatable {
    let counters: EvaluatorCounters
    let cutoff: SafetyReason?
    let warning: SafetyReason?
}

enum SafetyEvaluator {
    static func evaluate(sample: SafetySample,
                         settings: AppSettings,
                         previous: EvaluatorCounters,
                         timerDeadline: Date?,
                         now: Date) -> SafetyDecision {
        func next(_ count: Int, hit: Bool) -> Int { hit ? count + 1 : 0 }
        let counters = EvaluatorCounters(
            yellowCPU: next(previous.yellowCPU, hit: sample.cpuPercent.map { $0 >= settings.yellowCPU } ?? false),
            redCPU: next(previous.redCPU, hit: sample.cpuPercent.map { $0 >= settings.redCPU } ?? false),
            yellowTemperature: next(previous.yellowTemperature, hit: sample.temperatureC.map { $0 >= Double(settings.yellowTemperature) } ?? false),
            redTemperature: next(previous.redTemperature, hit: sample.temperatureC.map { $0 >= Double(settings.redTemperature) } ?? false)
        )

        var cutoff: SafetyReason?
        if sample.thermal == .serious || sample.thermal == .critical {
            cutoff = .thermal
        } else if counters.redCPU >= settings.consecutiveSamples {
            cutoff = .cpu
        } else if counters.redTemperature >= settings.consecutiveSamples {
            cutoff = .temperature
        } else if settings.batteryCutoffEnabled,
                  sample.isOnBattery == true,
                  let charge = sample.batteryPercent,
                  charge <= settings.batteryCutoffPercent {
            cutoff = .battery
        } else if settings.turnOffWhenUnplugged, sample.isOnBattery == true {
            cutoff = .unplugged
        } else if let timerDeadline, timerDeadline <= now {
            cutoff = .timer
        }

        let warning: SafetyReason?
        if sample.thermal == .fair || sample.thermal == .unknown {
            warning = .thermal
        } else if counters.yellowCPU >= settings.consecutiveSamples {
            warning = .cpu
        } else if counters.yellowTemperature >= settings.consecutiveSamples {
            warning = .temperature
        } else {
            warning = nil
        }
        return SafetyDecision(counters: counters, cutoff: cutoff, warning: warning)
    }
}
