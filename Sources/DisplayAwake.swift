import Foundation
import IOKit.pwr_mgt

/// While sleep prevention is on, keeps the display from dimming into the screen
/// saver. The screen saver locks the Mac, which is why opening the lid asked for
/// a password or fingerprint even though the Mac never slept.
public final class DisplayAwake {
    private let lock = NSLock()
    private var assertionID: IOPMAssertionID = 0
    private var held = false

    public init() {}

    /// Idempotent: holds the assertion while `active` is true and releases it otherwise.
    public func setActive(_ active: Bool) {
        lock.lock()
        defer { lock.unlock() }
        guard active != held else { return }
        if active {
            let result = IOPMAssertionCreateWithName(
                kIOPMAssertPreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "HeatGuard keeps the display awake while sleep prevention is on" as CFString,
                &assertionID)
            held = result == kIOReturnSuccess
        } else {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
            held = false
        }
    }
}

/// Reads whether the lid is closed from the power-management root domain. Returns false when unknown.
public enum LidState {
    public static func isClosed() -> Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        let value = IORegistryEntryCreateCFProperty(service, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)
        return (value?.takeRetainedValue() as? Bool) ?? false
    }
}
