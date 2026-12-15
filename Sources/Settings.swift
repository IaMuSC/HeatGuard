import Foundation

public enum AutoOffOption: Int, CaseIterable {
    case off = 0
    case fifteen = 15
    case thirty = 30
    case oneHour = 60
    case twoHours = 120
    case fourHours = 240
    case eightHours = 480

    public var title: String {
        switch self {
        case .off: return L("timer.off")
        case .fifteen: return L("timer.15")
        case .thirty: return L("timer.30")
        case .oneHour: return L("timer.60")
        case .twoHours: return L("timer.120")
        case .fourHours: return L("timer.240")
        case .eightHours: return L("timer.480")
        }
    }
}

public struct AppSettings: Equatable {
    public var yellowCPU: Int = 75
    public var redCPU: Int = 85
    public var yellowTemperature: Int = 65
    public var redTemperature: Int = 80
    public var consecutiveSamples: Int = 3
    public var capybaraDisplay: CapybaraDisplayMode = .both
    public var batteryCutoffEnabled: Bool = true
    public var batteryCutoffPercent: Int = 20
    public var turnOffWhenUnplugged: Bool = false
    public var autoOffMinutes: Int = 120
    public var sampleIntervalSeconds: Int = 30

    /// Automatic on/off while a watched app or tool is running.
    public var autoTriggerEnabled: Bool = false
    /// Automatic turn-off. Applies to a session HeatGuard holds once a watched tool has run and exited.
    public var autoTriggerTurnOff: Bool = true
    /// Tokens from `TriggerItem.token`, e.g. `cli:claude`, `app:Cursor`.
    public var autoTriggerItems: [String] = TriggerPresets.defaultItems.map(\.token)
    /// How long after the last trigger exits before automatic turn-off.
    public var autoTriggerGraceSeconds: Int = 120
    /// Event notices (automatic on/off, safety cutoffs, timer). Failures always show.
    public var notificationsEnabled: Bool = true
    /// After a heat or CPU cutoff, turn sleep prevention back on once things cool down.
    /// Needs the complete passwordless rule, so it never asks for a password.
    public var autoResumeAfterCooldown: Bool = false

    public init() {}

    public var isValid: Bool {
        (1...100).contains(yellowCPU)
            && (1...100).contains(redCPU)
            && (30...110).contains(yellowTemperature)
            && (30...110).contains(redTemperature)
            && (1...10).contains(consecutiveSamples)
            && (1...100).contains(batteryCutoffPercent)
            && yellowCPU < redCPU
            && yellowTemperature < redTemperature
            && AutoOffOption(rawValue: autoOffMinutes) != nil
            && (5...600).contains(sampleIntervalSeconds)
    }

    public var validationError: String? {
        if !(1...100).contains(batteryCutoffPercent) {
            return L("settings.invalidBattery")
        }
        if yellowCPU >= redCPU || yellowTemperature >= redTemperature {
            return L("settings.invalidRelation")
        }
        return isValid ? nil : L("settings.invalid")
    }

    public static func load() -> AppSettings { Settings.current }

    public func save() { Settings.save(self) }
}

public enum Settings {
    // These five names are retained from 0.1.0 so existing preferences remain.
    public static let yellowCPUKey = "yellowBusy"
    public static let redCPUKey = "redBusy"
    public static let yellowTemperatureKey = "yellowTemp"
    public static let redTemperatureKey = "redTemp"
    public static let samplesKey = "samples"

    public static let batteryCutoffEnabledKey = "batteryCutoffEnabled"
    public static let batteryCutoffKey = "batteryCutoff"
    public static let turnOffOnUnplugKey = "turnOffOnUnplug"
    public static let autoOffMinutesKey = "autoOffMinutes"
    public static let sampleIntervalSecondsKey = "sampleIntervalSeconds"
    public static let autoTriggerEnabledKey = "autoTriggerEnabled"
    public static let autoTriggerTurnOffKey = "autoTriggerTurnOff"
    public static let autoTriggerItemsKey = "autoTriggerItems"
    public static let autoTriggerGraceKey = "autoTriggerGraceSeconds"
    public static let notificationsEnabledKey = "notificationsEnabled"
    public static let autoResumeAfterCooldownKey = "autoResumeAfterCooldown"
    public static let capybaraDisplayKey = "capybaraDisplay"

    public static func registerDefaults() {
        let defaults: [String: Any] = [
            yellowCPUKey: 75,
            redCPUKey: 85,
            yellowTemperatureKey: 65,
            redTemperatureKey: 80,
            samplesKey: 3,
            batteryCutoffEnabledKey: true,
            batteryCutoffKey: 20,
            turnOffOnUnplugKey: false,
            autoOffMinutesKey: 120,
            sampleIntervalSecondsKey: 30,
            autoTriggerEnabledKey: false,
            autoTriggerTurnOffKey: true,
            autoTriggerItemsKey: TriggerPresets.defaultItems.map(\.token),
            autoTriggerGraceKey: 120,
            notificationsEnabledKey: true,
            autoResumeAfterCooldownKey: false,
            capybaraDisplayKey: CapybaraDisplayMode.both.rawValue
        ]
        UserDefaults.standard.register(defaults: defaults)
    }

    public static var current: AppSettings {
        let defaults = UserDefaults.standard
        let values = AppSettings()
        var settings = values
        settings.yellowCPU = defaults.integer(forKey: yellowCPUKey)
        settings.redCPU = defaults.integer(forKey: redCPUKey)
        settings.yellowTemperature = defaults.integer(forKey: yellowTemperatureKey)
        settings.redTemperature = defaults.integer(forKey: redTemperatureKey)
        settings.consecutiveSamples = defaults.integer(forKey: samplesKey)
        settings.capybaraDisplay = CapybaraDisplayMode(rawValue: defaults.integer(forKey: capybaraDisplayKey)) ?? .both
        settings.batteryCutoffEnabled = defaults.bool(forKey: batteryCutoffEnabledKey)
        settings.batteryCutoffPercent = defaults.integer(forKey: batteryCutoffKey)
        settings.turnOffWhenUnplugged = defaults.bool(forKey: turnOffOnUnplugKey)
        settings.autoOffMinutes = defaults.integer(forKey: autoOffMinutesKey)
        settings.sampleIntervalSeconds = defaults.integer(forKey: sampleIntervalSecondsKey)
        settings.autoTriggerEnabled = defaults.bool(forKey: autoTriggerEnabledKey)
        settings.autoTriggerTurnOff = defaults.bool(forKey: autoTriggerTurnOffKey)
        // Unknown or malformed tokens are dropped rather than invalidating every setting.
        let stored = defaults.stringArray(forKey: autoTriggerItemsKey) ?? []
        settings.autoTriggerItems = stored.compactMap { TriggerItem.parse($0)?.token }
        let grace = defaults.integer(forKey: autoTriggerGraceKey)
        settings.autoTriggerGraceSeconds = (30...1800).contains(grace) ? grace : 120
        settings.notificationsEnabled = defaults.bool(forKey: notificationsEnabledKey)
        settings.autoResumeAfterCooldown = defaults.bool(forKey: autoResumeAfterCooldownKey)
        return sanitized(settings)
    }

    /// Resets only the fields that are out of range, so one bad value does not discard the rest.
    static func sanitized(_ stored: AppSettings) -> AppSettings {
        var s = stored
        let d = AppSettings()
        if !(1...100).contains(s.yellowCPU) || !(1...100).contains(s.redCPU) || s.yellowCPU >= s.redCPU {
            s.yellowCPU = d.yellowCPU
            s.redCPU = d.redCPU
        }
        if !(30...110).contains(s.yellowTemperature) || !(30...110).contains(s.redTemperature)
            || s.yellowTemperature >= s.redTemperature {
            s.yellowTemperature = d.yellowTemperature
            s.redTemperature = d.redTemperature
        }
        if !(1...10).contains(s.consecutiveSamples) { s.consecutiveSamples = d.consecutiveSamples }
        if !(1...100).contains(s.batteryCutoffPercent) { s.batteryCutoffPercent = d.batteryCutoffPercent }
        if AutoOffOption(rawValue: s.autoOffMinutes) == nil { s.autoOffMinutes = d.autoOffMinutes }
        if !(5...600).contains(s.sampleIntervalSeconds) { s.sampleIntervalSeconds = d.sampleIntervalSeconds }
        return s
    }

    public static func save(_ settings: AppSettings) {
        let defaults = UserDefaults.standard
        defaults.set(settings.yellowCPU, forKey: yellowCPUKey)
        defaults.set(settings.redCPU, forKey: redCPUKey)
        defaults.set(settings.yellowTemperature, forKey: yellowTemperatureKey)
        defaults.set(settings.redTemperature, forKey: redTemperatureKey)
        defaults.set(settings.consecutiveSamples, forKey: samplesKey)
        defaults.set(settings.batteryCutoffEnabled, forKey: batteryCutoffEnabledKey)
        defaults.set(settings.batteryCutoffPercent, forKey: batteryCutoffKey)
        defaults.set(settings.turnOffWhenUnplugged, forKey: turnOffOnUnplugKey)
        defaults.set(settings.autoOffMinutes, forKey: autoOffMinutesKey)
        defaults.set(settings.sampleIntervalSeconds, forKey: sampleIntervalSecondsKey)
        defaults.set(settings.autoTriggerEnabled, forKey: autoTriggerEnabledKey)
        defaults.set(settings.autoTriggerTurnOff, forKey: autoTriggerTurnOffKey)
        defaults.set(settings.autoTriggerItems, forKey: autoTriggerItemsKey)
        defaults.set(settings.autoTriggerGraceSeconds, forKey: autoTriggerGraceKey)
        defaults.set(settings.notificationsEnabled, forKey: notificationsEnabledKey)
        defaults.set(settings.autoResumeAfterCooldown, forKey: autoResumeAfterCooldownKey)
        defaults.set(settings.capybaraDisplay.rawValue, forKey: capybaraDisplayKey)
    }

    public static func reset() {
        save(AppSettings())
    }

    // MARK: - Last stop

    private static let lastStopAtKey = "lastStopAt"
    private static let lastStopReasonKey = "lastStopReason"

    /// Only the most recent stop is kept. `reason` is a localization key (for example
    /// "stop.quit"), so the text follows the current language when it is shown.
    public static func recordStop(_ reason: String, at date: Date = Date()) {
        UserDefaults.standard.set(date.timeIntervalSince1970, forKey: lastStopAtKey)
        UserDefaults.standard.set(reason, forKey: lastStopReasonKey)
    }

    public static func lastStop() -> (date: Date, reason: String)? {
        let defaults = UserDefaults.standard
        guard let reason = defaults.string(forKey: lastStopReasonKey) else { return nil }
        let seconds = defaults.double(forKey: lastStopAtKey)
        guard seconds > 0 else { return nil }
        return (Date(timeIntervalSince1970: seconds), reason)
    }
}
