import Foundation

/// The menu-bar glyph, derived from controller state only.
///
/// Pure on purpose: the cup is the app's main indicator and it must follow the
/// *state*, not whichever code path happened to rebuild the menu. In 1.1.x the
/// image assignment lived next to the menu rebuild, so a change that did not
/// rebuild the menu (or a stale in-flight sample) left the empty cup showing
/// after turn-on. Deriving the appearance here lets the delegate apply it on
/// every state change, and lets tests pin the state -> symbol mapping.
public enum StatusIcon {
    public static let enabledSymbol = "cup.and.saucer.fill"
    public static let disabledSymbol = "cup.and.saucer"
    /// Shown when the power state could not be read, so it is neither "on" nor "off".
    public static let unknownSymbol = "questionmark.circle"

    public struct Appearance: Equatable {
        public let symbolName: String
        public let badge: String

        public init(symbolName: String, badge: String) {
            self.symbolName = symbolName
            self.badge = badge
        }
    }

    public static func badge(for level: AlertLevel) -> String {
        switch level {
        case .normal: return ""
        // Yellow is shown in the menu and Settings only; the menu-bar item stays as it is.
        case .yellow: return ""
        case .red: return " 🔴"
        }
    }

    public static func appearance(sleepDisabled: Bool, alertLevel: AlertLevel) -> Appearance {
        Appearance(symbolName: sleepDisabled ? enabledSymbol : disabledSymbol,
                   badge: badge(for: alertLevel))
    }

    /// Convenience for tests and for callers holding a whole `PowerStatus`.
    public static func appearance(for status: PowerStatus) -> Appearance {
        guard status.available else {
            return Appearance(symbolName: unknownSymbol, badge: "")
        }
        return appearance(sleepDisabled: status.reading.sleepDisabled, alertLevel: status.alertLevel)
    }
}
