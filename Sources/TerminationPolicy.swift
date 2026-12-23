import CoreServices
import Foundation

/// Decides whether a termination belongs to logout, shutdown or restart. Those must
/// never open the administrator password dialog, because the session is going away.
public enum TerminationPolicy {
    /// Values of `keyAEQuitReason` that AppKit sends when the session is ending.
    public static let systemQuitReasons: Set<UInt32> = [
        UInt32(truncatingIfNeeded: kAELogOut),
        UInt32(truncatingIfNeeded: kAEReallyLogOut),
        UInt32(truncatingIfNeeded: kAEShowRestartDialog),
        UInt32(truncatingIfNeeded: kAERestart),
        UInt32(truncatingIfNeeded: kAEShowShutdownDialog),
        UInt32(truncatingIfNeeded: kAEShutDown),
    ]

    /// True when logout/shutdown/restart is underway: a power-off notice was received,
    /// or the quit event carries a system quit reason. A plain user Quit is false.
    public static func isSystemTermination(quitReason: UInt32?, powerOffNoticed: Bool) -> Bool {
        if powerOffNoticed { return true }
        guard let quitReason else { return false }
        return systemQuitReasons.contains(quitReason)
    }
}
