import Foundation

/// Where the capybara is shown. The menu-bar glyph is the default; the desktop
/// widget is a small draggable window; both shows the two at once.
public enum CapybaraDisplayMode: Int, CaseIterable {
    case menuBar = 0
    case desktop = 1
    case both = 2

    public var showsMenuBar: Bool { self != .desktop }
    public var showsDesktop: Bool { self != .menuBar }

    public var localizationKey: String {
        switch self {
        case .menuBar: return "capybara.display.menuBar"
        case .desktop: return "capybara.display.desktop"
        case .both: return "capybara.display.both"
        }
    }
}

/// Pure rules for the capybara glyph. No AppKit here, so the self-test can pin
/// the mapping from readings to animation without drawing anything.
public enum CapybaraModel {
    /// Frames in one walk cycle; the renderer draws this many poses.
    public static let frameCount = 4

    /// Seconds per walk frame. Sleep prevention off means the capybara rests
    /// (nil: no animation). Sleep prevention on means it walks: slow at 0% CPU,
    /// fast at 100% CPU, linear in between. Missing CPU data counts as idle.
    public static let slowestFrameInterval: TimeInterval = 1.0
    public static let fastestFrameInterval: TimeInterval = 0.12

    public static func frameInterval(sleepDisabled: Bool, cpuBusy: Double?) -> TimeInterval? {
        guard sleepDisabled else { return nil }
        let busy = max(0, min(100, cpuBusy ?? 0)) / 100
        return slowestFrameInterval + (fastestFrameInterval - slowestFrameInterval) * busy
    }

    /// Sweat drops follow the temperature thresholds the user already set:
    /// none below the yellow line, one at yellow, two at red. A missing
    /// temperature reading never shows sweat, since nil is not a temperature.
    public static func sweatDrops(temperatureC: Double?, yellow: Int, red: Int) -> Int {
        guard let temperatureC else { return 0 }
        if temperatureC >= Double(red) { return 2 }
        if temperatureC >= Double(yellow) { return 1 }
        return 0
    }
}
