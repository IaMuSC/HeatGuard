import Foundation
import Darwin

struct CommandResult {
    let status: Int32
    let output: String
    let error: String
}

enum CommandRunner {
    static func run(_ path: String, _ arguments: [String]) -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        do {
            try process.run()
            let output = stdout.fileHandleForReading.readDataToEndOfFile()
            let error = stderr.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return CommandResult(status: process.terminationStatus,
                                 output: String(decoding: output, as: UTF8.self),
                                 error: String(decoding: error, as: UTF8.self))
        } catch {
            return CommandResult(status: -1, output: "", error: error.localizedDescription)
        }
    }
}

enum PowerCommandResult: Equatable {
    case success
    case cancelled
    case failure(String)
}

protocol OwnershipPowerBackend {
    func readSleepDisabled() -> Bool?
    func setSleepDisabled(_ enabled: Bool, allowAdministratorPrompt: Bool) -> PowerCommandResult
    func passwordlessOffRuleInstalled(for user: String) -> Bool?
    func installPasswordlessOffRule(for user: String) -> PowerCommandResult
}

enum AppleScriptEscaping {
    static func escape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\t", with: "\\t")
    }

    static func literal(_ value: String) -> String { "\"\(escape(value))\"" }
}

enum SudoersScriptBuilder {
    static let rulePath = "/etc/sudoers.d/heatguard-off"

    static func rule(for user: String) -> String? {
        guard user.range(of: #"^[A-Za-z_][A-Za-z0-9_-]*\$?$"#, options: .regularExpression) != nil else {
            return nil
        }
        return "\(user) ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0"
    }

    static func installationScript(for user: String) -> String? {
        guard let line = rule(for: user) else { return nil }
        return """
        set -eu
        tmp=$(/usr/bin/mktemp /tmp/heatguard-off.XXXXXX)
        trap '/bin/rm -f "$tmp"' EXIT
        /usr/bin/printf '%s\\n' '\(line)' > "$tmp"
        /usr/sbin/visudo -cf "$tmp"
        if [ -e \(rulePath) ]; then
          /usr/bin/cmp -s "$tmp" \(rulePath) || { /usr/bin/printf '%s\\n' 'Refusing to overwrite an existing HeatGuard rule' >&2; exit 1; }
          exit 0
        fi
        /usr/bin/install -o root -g wheel -m 0440 "$tmp" \(rulePath)
        /usr/sbin/visudo -cf \(rulePath)
        """
    }
}

struct OwnershipRealPowerBackend: OwnershipPowerBackend {
    func readSleepDisabled() -> Bool? {
        let result = CommandRunner.run("/usr/bin/pmset", ["-g"])
        guard result.status == 0 else { return nil }
        for line in result.output.split(whereSeparator: \.isNewline) where line.contains("SleepDisabled") {
            guard let value = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).last else { return nil }
            if value == "1" { return true }
            if value == "0" { return false }
            return nil
        }
        return nil
    }

    func setSleepDisabled(_ enabled: Bool, allowAdministratorPrompt: Bool) -> PowerCommandResult {
        if !enabled {
            let direct = CommandRunner.run("/usr/bin/sudo", ["-n", "/usr/bin/pmset", "-a", "disablesleep", "0"])
            if direct.status == 0 { return .success }
            if !allowAdministratorPrompt { return .failure("passwordless pmset rule is unavailable") }
        }

        let value = enabled ? "1" : "0"
        let shellCommand = "/usr/bin/pmset -a disablesleep \(value)"
        let script = "do shell script \(AppleScriptEscaping.literal(shellCommand)) with administrator privileges"
        let result = CommandRunner.run("/usr/bin/osascript", ["-e", script])
        if result.status == 0 { return .success }
        if result.error.contains("-128") { return .cancelled }
        return .failure(result.error.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func passwordlessOffRuleInstalled(for user: String) -> Bool? {
        guard let expected = SudoersScriptBuilder.rule(for: user) else { return false }
        let result = CommandRunner.run("/usr/bin/sudo", ["-n", "-l", "/usr/bin/pmset", "-a", "disablesleep", "0"])
        guard result.status == 0 else { return false }
        return (result.output + result.error).contains(expected) && (result.output + result.error).contains("NOPASSWD")
    }

    func installPasswordlessOffRule(for user: String) -> PowerCommandResult {
        guard let shell = SudoersScriptBuilder.installationScript(for: user) else {
            return .failure("unsupported account name")
        }
        let script = "do shell script \(AppleScriptEscaping.literal(shell)) with administrator privileges"
        let result = CommandRunner.run("/usr/bin/osascript", ["-e", script])
        if result.status == 0 { return .success }
        if result.error.contains("-128") { return .cancelled }
        return .failure(result.error.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

protocol OwnershipPersistence {
    func load() throws -> OwnershipRecord?
    func save(_ record: OwnershipRecord) throws
    func clear() throws
}

struct FileOwnershipStore: OwnershipPersistence {
    let fileURL: URL

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            self.fileURL = base.appendingPathComponent("HeatGuard", isDirectory: true).appendingPathComponent("state.json")
        }
    }

    func load() throws -> OwnershipRecord? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(OwnershipRecord.self, from: Data(contentsOf: fileURL))
    }

    func save(_ record: OwnershipRecord) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(record).write(to: fileURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    func clear() throws {
        if FileManager.default.fileExists(atPath: fileURL.path) { try FileManager.default.removeItem(at: fileURL) }
    }
}

extension OwnershipStore: OwnershipPersistence {}

enum OwnershipAssessment: Equatable {
    case disabled
    case owned
    case enabledBySomethingElse
    case stale(OwnershipMarker)
    case unknown
}

enum OwnershipOperationResult: Equatable {
    case completed
    case alreadyEnabled(OwnershipAssessment)
    case notOwned
    case cancelled
    case failed(String)
}

enum RestoreTrigger {
    case quit
    case signal
    case logoutOrShutdown
}

final class PowerOwnershipManager {
    private let backend: OwnershipPowerBackend
    private let store: OwnershipPersistence
    let processID: Int32
    private let processStartTime: (Int32) -> TimeInterval?
    private let now: () -> Date

    init(backend: OwnershipPowerBackend,
         store: OwnershipPersistence,
         processID: Int32 = Int32(ProcessInfo.processInfo.processIdentifier),
         processStartTime: @escaping (Int32) -> TimeInterval? = OwnershipStore.processStartTime,
         now: @escaping () -> Date = Date.init) {
        self.backend = backend
        self.store = store
        self.processID = processID
        self.processStartTime = processStartTime
        self.now = now
    }

    func assessment(processIsAlive: (Int32) -> Bool) -> OwnershipAssessment {
        guard let enabled = backend.readSleepDisabled() else { return .unknown }
        guard enabled else { return .disabled }
        guard let marker = try? store.load() else { return .enabledBySomethingElse }
        if isCurrentProcess(marker) { return .owned }
        return isStale(marker, processIsAlive: processIsAlive) ? .stale(marker) : .enabledBySomethingElse
    }

    func enable() -> OwnershipOperationResult {
        guard let enabled = backend.readSleepDisabled() else { return .failed("could not read current power state") }
        if enabled { return .alreadyEnabled(assessment(processIsAlive: Self.processIsAlive)) }

        do { try store.save(currentRecord(enabledAt: now())) }
        catch { return .failed("could not save ownership marker: \(error.localizedDescription)") }

        switch backend.setSleepDisabled(true, allowAdministratorPrompt: true) {
        case .success: return .completed
        case .cancelled:
            try? store.clear()
            return .cancelled
        case .failure(let message):
            try? store.clear()
            return .failed(message)
        }
    }

    func manualDisable() -> OwnershipOperationResult {
        switch backend.setSleepDisabled(false, allowAdministratorPrompt: true) {
        case .success:
            do { try clearMarkerOwnedByThisProcess() } catch { return .failed("sleep was restored but marker cleanup failed: \(error.localizedDescription)") }
            return .completed
        case .cancelled: return .cancelled
        case .failure(let message): return .failed(message)
        }
    }

    func restoreIfOwned(allowAdministratorPrompt: Bool) -> OwnershipOperationResult {
        guard let enabled = backend.readSleepDisabled() else { return .failed("could not read current power state") }
        guard enabled else {
            do { try clearMarkerOwnedByThisProcess() } catch { return .failed("sleep is already enabled but marker cleanup failed: \(error.localizedDescription)") }
            return .completed
        }
        guard let marker = try? store.load(), isCurrentProcess(marker) else { return .notOwned }

        switch backend.setSleepDisabled(false, allowAdministratorPrompt: allowAdministratorPrompt) {
        case .success:
            do { try clearMarkerOwnedByThisProcess() } catch { return .failed("sleep was restored but marker cleanup failed: \(error.localizedDescription)") }
            return .completed
        case .cancelled: return .cancelled
        case .failure(let message): return .failed(message)
        }
    }

    func restore(for trigger: RestoreTrigger, allowAdministratorPrompt: Bool = true) -> OwnershipOperationResult {
        _ = trigger
        return restoreIfOwned(allowAdministratorPrompt: allowAdministratorPrompt)
    }

    func resolveStaleMarker(turnOff: Bool) -> OwnershipOperationResult {
        guard case .stale = assessment(processIsAlive: Self.processIsAlive) else { return .notOwned }
        if turnOff {
            switch backend.setSleepDisabled(false, allowAdministratorPrompt: true) {
            case .success:
                do { try store.clear() } catch { return .failed("sleep was restored but marker cleanup failed: \(error.localizedDescription)") }
                return .completed
            case .cancelled: return .cancelled
            case .failure(let message): return .failed(message)
            }
        }
        do {
            try store.save(currentRecord(enabledAt: now()))
            return .completed
        } catch {
            return .failed("could not adopt the existing setting: \(error.localizedDescription)")
        }
    }

    private func clearMarkerOwnedByThisProcess() throws {
        guard let marker = try store.load(), isCurrentProcess(marker) else { return }
        try store.clear()
    }

    private func currentRecord(enabledAt: Date) -> OwnershipRecord {
        OwnershipRecord(pid: processID,
                        processStartTime: processStartTime(processID) ?? 0,
                        enabledAt: enabledAt)
    }

    private func isCurrentProcess(_ record: OwnershipRecord) -> Bool {
        guard record.pid == processID,
              let observed = processStartTime(record.pid),
              record.processStartTime > 0 else { return false }
        return abs(observed - record.processStartTime) <= 1
    }

    private func isStale(_ record: OwnershipRecord, processIsAlive: (Int32) -> Bool) -> Bool {
        guard processIsAlive(record.pid) else { return true }
        guard let observed = processStartTime(record.pid),
              record.processStartTime > 0 else { return false }
        return abs(observed - record.processStartTime) > 1
    }

    static func processIsAlive(_ pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        if kill(pid, 0) == 0 { return true }
        return errno == EPERM
    }
}
