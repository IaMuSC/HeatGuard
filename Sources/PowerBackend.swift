import Foundation
import IOKit.ps

public protocol PowerBackend: AnyObject {
    func readPowerState(completion: @escaping (PowerReading?) -> Void)
    func setSleepDisabled(_ enabled: Bool,
                          allowPrompt: Bool,
                          completion: @escaping (SetResult) -> Void)
    /// `requireBiometrics` is only used when turning sleep prevention ON. It is
    /// false for unattended automatic turn-on, which must never ask for Touch ID.
    func setSleepDisabled(_ enabled: Bool,
                          requireBiometrics: Bool,
                          allowPrompt: Bool,
                          completion: @escaping (SetResult) -> Void)
}

/// Backends that predate Touch ID keep their existing behavior.
extension PowerBackend {
    public func setSleepDisabled(_ enabled: Bool,
                                 requireBiometrics: Bool,
                                 allowPrompt: Bool,
                                 completion: @escaping (SetResult) -> Void) {
        setSleepDisabled(enabled, allowPrompt: allowPrompt, completion: completion)
    }
}

public final class RealPowerBackend: PowerBackend {
    public init() {}

    public func readPowerState(completion: @escaping (PowerReading?) -> Void) {
        // pmset -g is read-only and runs on ProcessRunner's worker queue.
        ProcessRunner.run("/usr/bin/pmset", ["-g"], timeout: 5) { result in
            guard let result, result.status == 0,
                  let sleepDisabled = Self.parseSleepDisabled(result.stdout) else {
                completion(nil)
                return
            }
            let source = Self.powerSource()
            let reading = PowerReading(sleepDisabled: sleepDisabled,
                                       batteryPercent: source.batteryPercent,
                                       onAC: source.onAC,
                                       thermal: ThermalSeverity(ProcessInfo.processInfo.thermalState))
            completion(reading)
        }
    }

    public static func parseSleepDisabled(_ text: String) -> Bool? {
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            let fields = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if fields.first == "SleepDisabled" {
                guard fields.count == 2,
                      let value = fields.last,
                      value == "0" || value == "1" else { return nil }
                return value == "1"
            }
        }
        return nil
    }

    private static func powerSource() -> (batteryPercent: Double?, onAC: Bool) {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source).takeUnretainedValue() as? [String: Any],
                  let type = description["Type"] as? String,
                  type.contains("Battery") else {
                continue
            }
            let state = description[kIOPSPowerSourceStateKey as String] as? String ?? ""
            let onAC = state == (kIOPSACPowerValue as String)
            guard let current = description[kIOPSCurrentCapacityKey as String] as? NSNumber,
                  let maximum = description[kIOPSMaxCapacityKey as String] as? NSNumber,
                  maximum.doubleValue > 0 else {
                return (nil, onAC)
            }
            return (max(0, min(100, current.doubleValue / maximum.doubleValue * 100)), onAC)
        }
        // Macs with no battery are AC powered. If IOKit exposes no battery,
        // battery-based cutoffs are intentionally not applicable.
        return (nil, true)
    }

    public func setSleepDisabled(_ enabled: Bool,
                                 allowPrompt: Bool,
                                 completion: @escaping (SetResult) -> Void) {
        setSleepDisabled(enabled, requireBiometrics: false, allowPrompt: allowPrompt, completion: completion)
    }

    public func setSleepDisabled(_ enabled: Bool,
                                 requireBiometrics: Bool,
                                 allowPrompt: Bool,
                                 completion: @escaping (SetResult) -> Void) {
        if !enabled {
            // Turning off never asks for a fingerprint: the passwordless rule
            // covers the exact `disablesleep 0` command and is tried first.
            // The 5 s timeout used to send a slow-but-valid `sudo -n` down the
            // password path. 15 s still returns quickly when the rule is absent.
            ProcessRunner.run("/usr/bin/sudo",
                              ["-n"] + SudoersInstaller.allowedCommand,
                              timeout: 15) { result in
                if result?.status == 0 {
                    completion(.succeeded)
                } else if !allowPrompt {
                    completion(.failed(L("error.passwordRuleMissing")))
                } else {
                    self.adminPrompt(enabled: false, completion: completion)
                }
            }
            return
        }
        if requireBiometrics {
            // Only one prompt, ever. Touch ID cannot grant root, so:
            // - the passwordless ON rule is installed: Touch ID, then `sudo -n` (no password);
            // - it is not installed: the administrator password alone (no Touch ID before it).
            ProcessRunner.run("/usr/bin/sudo", ["-n", "-l"] + SudoersInstaller.allowedOnCommand,
                              timeout: 15) { ruleCheck in
                DispatchQueue.main.async {
                    if ruleCheck?.status == 0 {
                        BiometricAuthenticator.authenticate(reason: L("touchid.enable.reason")) { result in
                            switch result {
                            case .succeeded:
                                // Touch ID already was the one prompt. If the passwordless command still
                                // fails, report it instead of asking for the password a second time.
                                ProcessRunner.run("/usr/bin/sudo", ["-n"] + SudoersInstaller.allowedOnCommand,
                                                  timeout: 15) { result in
                                    if result?.status == 0 {
                                        completion(.succeeded)
                                    } else if allowPrompt {
                                        // Last resort only: the passwordless command did not work.
                                        self.adminPrompt(enabled: true, completion: completion)
                                    } else {
                                        completion(.failed(L("error.passwordRuleMissingOn")))
                                    }
                                }
                            case .cancelled:
                                completion(.cancelled)
                            case .failed(let message):
                                completion(.failed(message))
                            }
                        }
                    } else if allowPrompt {
                        self.adminPrompt(enabled: true, completion: completion)
                    } else {
                        completion(.failed(L("error.passwordRuleMissingOn")))
                    }
                }
            }
            return
        }
        enableUsingPasswordlessOrAdmin(allowPrompt: allowPrompt, completion: completion)
    }

    /// `sudo -n` is tried first so no password is needed when the rule covers ON.
    /// Without the rule (or if sudo rejects it) the administrator prompt is still
    /// available, exactly as in 1.1.1.
    private func enableUsingPasswordlessOrAdmin(allowPrompt: Bool,
                                                completion: @escaping (SetResult) -> Void) {
        ProcessRunner.run("/usr/bin/sudo",
                          ["-n"] + SudoersInstaller.allowedOnCommand,
                          timeout: 15) { result in
            if result?.status == 0 {
                completion(.succeeded)
            } else if !allowPrompt {
                completion(.failed(L("error.passwordRuleMissingOn")))
            } else {
                self.adminPrompt(enabled: true, completion: completion)
            }
        }
    }

    private func adminPrompt(enabled: Bool, completion: @escaping (SetResult) -> Void) {
        let command = "/usr/bin/pmset -a disablesleep \(enabled ? "1" : "0")"
        let script = "do shell script \(ScriptEscaping.quoteAppleScriptString(command)) with administrator privileges"
        ProcessRunner.run("/usr/bin/osascript", ["-e", script], timeout: 180) { result in
            guard let result else {
                completion(.failed(L("error.readState")))
                return
            }
            if result.status == 0 {
                completion(.succeeded)
            } else if result.stderr.contains("-128") {
                completion(.cancelled)
            } else {
                let message = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                completion(.failed(message.isEmpty ? L("error.readState") : message))
            }
        }
    }
}

/// An in-memory implementation used by self-tests. It never spawns a process.
public final class FakePowerBackend: PowerBackend {
    private let lock = NSLock()
    public var reading: PowerReading
    public var setResult: SetResult = .succeeded
    public var setCalls: [(enabled: Bool, allowPrompt: Bool)] = []
    /// Records the Touch ID requirement separately so tests can prove that an
    /// unattended automatic turn-on never asks for a fingerprint.
    public var biometricRequests: [(enabled: Bool, required: Bool)] = []
    /// Set to simulate the user cancelling Touch ID.
    public var biometricResult: BiometricResult = .succeeded

    public init(reading: PowerReading = PowerReading()) {
        self.reading = reading
    }

    public func readPowerState(completion: @escaping (PowerReading?) -> Void) {
        lock.lock()
        let value = reading
        lock.unlock()
        completion(value)
    }

    public func setSleepDisabled(_ enabled: Bool,
                                 allowPrompt: Bool,
                                 completion: @escaping (SetResult) -> Void) {
        lock.lock()
        setCalls.append((enabled: enabled, allowPrompt: allowPrompt))
        let result = setResult
        if result == .succeeded {
            reading.sleepDisabled = enabled
        }
        lock.unlock()
        completion(result)
    }

    public func setSleepDisabled(_ enabled: Bool,
                                 requireBiometrics: Bool,
                                 allowPrompt: Bool,
                                 completion: @escaping (SetResult) -> Void) {
        lock.lock()
        biometricRequests.append((enabled: enabled, required: requireBiometrics))
        lock.unlock()
        setSleepDisabled(enabled, allowPrompt: allowPrompt, completion: completion)
    }
}
