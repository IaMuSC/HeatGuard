import Foundation

/// Builds and installs the optional passwordless rule used by automatic
/// turn-off. Installation is always explicit; nothing in the sampling path
/// calls `install` on its own.
public enum SudoersInstaller {
    public static let path = "/etc/sudoers.d/heatguard-off"

    public static func rule(username: String = NSUserName()) -> String? {
        guard !username.isEmpty,
              !username.contains(where: { $0.isWhitespace || $0 == "\"" || $0 == "'" }) else {
            return nil
        }
        return "\(username) ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0"
    }

    public static func generateInstallScript(tempPath: String,
                                             username: String = NSUserName()) -> String? {
        guard let _ = rule(username: username) else { return nil }
        let shellCommand = "/usr/bin/install -m 0440 -o root -g wheel \(ScriptEscaping.quoteShellArgument(tempPath)) \(ScriptEscaping.quoteShellArgument(path))"
        return "do shell script \(ScriptEscaping.quoteAppleScriptString(shellCommand)) with administrator privileges"
    }

    /// A read-only status check. It asks sudo to list this exact command with
    /// `-l -n`; it never executes `pmset` or modifies any policy.
    public static func isInstalled(username: String = NSUserName(),
                                   completion: @escaping (Bool) -> Void) {
        ProcessRunner.run("/usr/bin/sudo",
                          ["-n", "-l", "/usr/bin/pmset", "-a", "disablesleep", "0"],
                          timeout: 5) { result in
            completion(result?.status == 0)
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
                    completion(.failed(message.isEmpty ? L("error.ruleInstall") : message))
                }
            }
        }
    }

    private static func writeValidatedTemporaryFile(_ content: String) -> URL? {
        let directory = FileManager.default.temporaryDirectory
        let url = directory.appendingPathComponent("heatguard-sudoers-\(UUID().uuidString)")
        do {
            try content.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            return url
        } catch {
            return nil
        }
    }
}