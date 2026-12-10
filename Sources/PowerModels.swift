import Foundation

public enum ThermalSeverity: Int, Comparable {
    case nominal = 0
    case fair = 1
    case serious = 2
    case critical = 3

    public static func < (lhs: ThermalSeverity, rhs: ThermalSeverity) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public init(_ state: ProcessInfo.ThermalState) {
        switch state {
        case .nominal: self = .nominal
        case .fair: self = .fair
        case .serious: self = .serious
        case .critical: self = .critical
        @unknown default: self = .critical
        }
    }

    public var title: String {
        switch self {
        case .nominal: return L("thermal.nominal")
        case .fair: return L("thermal.fair")
        case .serious: return L("thermal.serious")
        case .critical: return L("thermal.critical")
        }
    }
}

public struct PowerReading: Equatable {
    public var sleepDisabled: Bool
    public var batteryPercent: Double?
    public var onAC: Bool
    public var thermal: ThermalSeverity

    public init(sleepDisabled: Bool = false,
                batteryPercent: Double? = nil,
                onAC: Bool = true,
                thermal: ThermalSeverity = .nominal) {
        self.sleepDisabled = sleepDisabled
        self.batteryPercent = batteryPercent
        self.onAC = onAC
        self.thermal = thermal
    }
}

public enum SetResult: Equatable {
    case succeeded
    case cancelled
    case failed(String)
}

public enum AlertLevel: Int, Comparable {
    case normal = 0
    case yellow = 1
    case red = 2

    public static func < (lhs: AlertLevel, rhs: AlertLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}
