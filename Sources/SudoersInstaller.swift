import Foundation

/// Builds and installs the optional passwordless rule used by automatic
/// turn-off. Installation is always explicit; nothing in the sampling path
/// calls `install` on its own.
public enum SudoersInstaller {
    public static let path = "/etc/sudoers.d/heatguard-off"

    public static func rule(username: String = NSUserName()) -> String? {
        guard username.range(of: #"^[A-Za-z_][A-Za-z0-9_-]*\$?$"#, options: .regularExpression) != nil else {
            return nil
        }
        return "\(username) ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0"
    }

    public static func generateInstallScript(tempPath: String,
                                             username: String = NSUserName()) -> String? {
        guard let _ = rule(username: username) else { return nil }
        let temp = ScriptEscaping.quoteShellArgument(tempPath)
        let target = ScriptEscaping.quoteShellArgument(path)
        let shellCommand = """
        set -eu
        /usr/sbin/visudo -cf \(temp)
        if [ -e \(target) ]; then
          /usr/bin/cmp -s \(temp) \(target) || { /usr/bin/printf '%s\\n' 'Refusing to overwrite a different existing HeatGuard rule' >&2; exit 1; }
          [ "$(/usr/bin/stat -f '%Su:%Sg:%Lp' \(target))" = 'root:wheel:440' ] || { /usr/bin/printf '%s\\n' 'Existing HeatGuard rule has unexpected owner or permissions' >&2; exit 1; }
        else
          /usr/bin/install -m 0440 -o root -g wheel \(temp) \(target)
        fi
        /usr/sbin/visudo -cf \(target)
        """
        return "do shell script \(ScriptEscaping.quoteAppleScriptString(shellCommand)) with administrator privileges"
    }

    /// A read-only check for exact contents, owner/mode, and visudo validity.
    /// It never executes `pmset` or modifies any policy.
    public static func isInstalled(username: String = NSUserName(),
                                   completion: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            guard let expected = rule(username: username),
                  let contents = try? String(contentsOfFile: path, encoding: .utf8),
                  contents == expected + "\n" else {
                completion(false)
                return
            }
            ProcessRunner.run("/usr/bin/stat", ["-f", "%Su:%Sg:%Lp", path], timeout: 5) { statResult in
                guard statResult?.status == 0,
                      statResult?.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "root:wheel:440" else {
                    completion(false)
                    return
                }
                ProcessRunner.run("/usr/sbin/visudo", ["-cf", path], timeout: 5) { result in
                    completion(result?.status == 0)
                }
            }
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
