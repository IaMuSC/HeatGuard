import Foundation

/// The state of the optional passwordless rule, from sudo's own point of view.
public enum PasswordlessRuleState: Equatable {
    /// Neither command is allowed without a password.
    case none
    /// Only `disablesleep 0` is allowed; the 1.1.x rule can be upgraded.
    case offOnly
    /// Both `disablesleep 1` and `disablesleep 0` are allowed.
    case onAndOff

    public var allowsOff: Bool { self == .offOnly || self == .onAndOff }
    public var allowsOn: Bool { self == .onAndOff }
    public var needsUpgrade: Bool { self == .offOnly }
    /// Localization key suffix for the Settings status line.
    public var labelKey: String {
        switch self {
        case .none: return "settings.touchID.rule.none"
        case .offOnly: return "settings.touchID.rule.offOnly"
        case .onAndOff: return "settings.touchID.rule.onAndOff"
        }
    }
}

/// Builds and installs the optional passwordless rule used by automatic
/// turn-off and, from 1.1.2 on, by manual/automatic turn-on. Installation is
/// always explicit; nothing in the sampling path calls `install` on its own.
public enum SudoersInstaller {
    /// The filename this app writes. Releases up to 1.1.0 used `heatguard-off`
    /// (no hyphen), which did not match the rule installed on the Mac. Detection
    /// no longer depends on the name, so only the install target uses this path.
    public static let path = "/etc/sudoers.d/heat-guard-off"

    /// The commands the passwordless rule allows, as argv after `sudo -n`.
    /// `allowedCommand` (turn-off) is kept for the callers that only turn off.
    public static let allowedCommand = ["/usr/bin/pmset", "-a", "disablesleep", "0"]
    public static let allowedOnCommand = ["/usr/bin/pmset", "-a", "disablesleep", "1"]
    public static let allowedCommands = [allowedOnCommand, allowedCommand]

    /// Exact arguments only: sudoers matches a command with arguments literally,
    /// so no wildcard can widen this into an arbitrary pmset invocation.
    public static func rule(username: String = NSUserName()) -> String? {
        guard username.range(of: #"^[A-Za-z_][A-Za-z0-9_-]*\$?$"#, options: .regularExpression) != nil else {
            return nil
        }
        let commands = allowedCommands.map { $0.joined(separator: " ") }
        return "\(username) ALL=(root) NOPASSWD: \(commands.joined(separator: ", "))"
    }

    public static func generateInstallScript(tempPath: String,
                                             username: String = NSUserName()) -> String? {
        guard let _ = rule(username: username) else { return nil }
        let temp = ScriptEscaping.quoteShellArgument(tempPath)
        let target = ScriptEscaping.quoteShellArgument(path)
        // An existing rule is replaced only when it is clearly a HeatGuard rule
        // (it must mention disablesleep and pass visudo). That is what makes the
        // 1.1.x off-only rule upgradeable in place, one admin prompt total.
        let shellCommand = """
        set -eu
        /usr/sbin/visudo -cf \(temp)
        if [ -e \(target) ]; then
          /usr/bin/grep -q 'disablesleep' \(target) || { /usr/bin/printf '%s\\n' 'Refusing to replace a file that is not a HeatGuard rule' >&2; exit 1; }
        fi
        /usr/bin/install -m 0440 -o root -g wheel \(temp) \(target)
        /usr/sbin/visudo -cf \(target)
        """
        return "do shell script \(ScriptEscaping.quoteAppleScriptString(shellCommand)) with administrator privileges"
    }

    /// Asks sudo whether one command is allowed. `sudo -l <command>` only reports
    /// whether the command may run; it does not run pmset and it does not prompt
    /// (`-n`). The rule file itself is root:wheel 0440 and unreadable, so reading
    /// it always made the app report "rule missing" even when the rule worked.
    private static func isAllowed(_ command: [String], completion: @escaping (Bool) -> Void) {
        ProcessRunner.run("/usr/bin/sudo", ["-n", "-l"] + command, timeout: 10) { result in
            completion(result?.status == 0)
        }
    }

    /// Both commands are probed, because 1.1.x wrote a rule that covers only
    /// turn-off. That is the state that needs an upgrade.
    public static func state(username: String = NSUserName(),
                             completion: @escaping (PasswordlessRuleState) -> Void) {
        guard rule(username: username) != nil else {
            completion(.none)
            return
        }
        isAllowed(allowedOnCommand) { onAllowed in
            if onAllowed {
                completion(.onAndOff)
                return
            }
            isAllowed(allowedCommand) { offAllowed in
                completion(offAllowed ? .offOnly : .none)
            }
        }
    }

    /// Kept for callers that only need to know whether automatic turn-off works.
    public static func isInstalled(username: String = NSUserName(),
                                   completion: @escaping (Bool) -> Void) {
        state(username: username) { state in
            completion(state.allowsOff)
        }
    }

    public static func install(username: String = NSUserName(),
                               completion: @escaping (SetResult) -> Void) {
        guard let content = rule(username: username) else {
            completion(.failed(L("error.ruleValidation")))
            return
        }
        guard let tempURL = writeValidatedTemporaryFile(content) else {
            completion(.failed(L("error.ruleValidation")))
            return
        }

        ProcessRunner.run("/usr/sbin/visudo", ["-cf", tempURL.path], timeout: 10) { result in
            guard result?.status == 0 else {
                try? FileManager.default.removeItem(at: tempURL)
                completion(.failed(L("error.ruleValidation")))
                return
            }
            guard let script = generateInstallScript(tempPath: tempURL.path, username: username) else {
                try? FileManager.default.removeItem(at: tempURL)
                completion(.failed(L("error.ruleValidation")))
                return
            }
            ProcessRunner.run("/usr/bin/osascript", ["-e", script], timeout: 180) { result in
                try? FileManager.default.removeItem(at: tempURL)
                guard let result else {
                    completion(.failed(L("error.ruleInstall")))
                    return
                }
                if result.status == 0 {
                    completion(.succeeded)
                } else if result.stderr.contains("-128") {
                    completion(.cancelled)
                } else {
                    let message = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                    let failure = message.isEmpty ? L("error.ruleInstall") : L("error.ruleInstall") + ": " + message
                    completion(.failed(failure))
                }
            }
        }
    }

    private static func writeValidatedTemporaryFile(_ content: String) -> URL? {
        let directory = FileManager.default.temporaryDirectory
        let url = directory.appendingPathComponent("heatguard-sudoers-\(UUID().uuidString)")
        do {
            try (content + "\n").write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            return url
        } catch {
            return nil
        }
    }
}
