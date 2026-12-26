import Foundation

/// One thing HeatGuard watches for. Stored as a string token so it fits in
/// UserDefaults: `app:<name or bundle id>` for GUI apps and `cli:<process name>`
/// for command-line tools. A bare name with no prefix is read as a CLI tool.
public enum TriggerItem: Equatable, Hashable {
    case app(String)
    case cli(String)

    public static let maxLength = 80

    public var token: String {
        switch self {
        case .app(let name): return "app:" + name
        case .cli(let name): return "cli:" + name
        }
    }

    public var displayName: String {
        switch self {
        case .app(let name): return name
        case .cli(let name): return name
        }
    }

    /// Parses a stored token or a typed custom entry. Returns nil for empty,
    /// oversized, or control-character input so a typo cannot trigger anything.
    public static func parse(_ raw: String) -> TriggerItem? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        let item: TriggerItem
        if lower.hasPrefix("app:") {
            item = .app(String(trimmed.dropFirst(4)).trimmingCharacters(in: .whitespaces))
        } else if lower.hasPrefix("cli:") {
            item = .cli(String(trimmed.dropFirst(4)).trimmingCharacters(in: .whitespaces))
        } else {
            item = .cli(trimmed)
        }
        let name = item.displayName
        guard !name.isEmpty, name.count <= maxLength,
              !name.contains(where: { $0.isNewline || $0 == "/" || $0 == "," }) else { return nil }
        return item
    }
}

/// Named groups shown as checkboxes in Settings. Anything else the user types
/// goes into the custom field and is stored as a plain token.
public enum TriggerPresets {
    public static let claudeCode: [TriggerItem] = [.app("Claude"), .cli("claude")]
    public static let codex: [TriggerItem] = [.app("Codex"), .cli("codex")]
    public static let hermes: [TriggerItem] = [.app("Hermes"), .cli("hermes")]
    public static let ollama: [TriggerItem] = [.app("Ollama"), .cli("ollama")]
    public static let aiCLI: [TriggerItem] = claudeCode + codex + hermes + ollama
    /// Tokens from earlier releases that are no longer offered; dropped when settings are saved.
    public static let retiredTokens: Set<String> = Set(
        [TriggerItem.cli("gemini"), .cli("aider"), .cli("cursor-agent")].map(\.token))
    public static let cursor: [TriggerItem] = [.app("Cursor")]
    public static let antigravity: [TriggerItem] = [.app("Antigravity")]
    public static let windsurf: [TriggerItem] = [.app("Windsurf")]
    /// Off by default: a developer editor is open far more often than an agent runs.
    public static let vscode: [TriggerItem] = [.app("com.microsoft.VSCode")]

    public static let defaultItems: [TriggerItem] = aiCLI + cursor + antigravity + windsurf

    public static var all: [TriggerItem] { aiCLI + cursor + antigravity + windsurf + vscode }
}

/// Per-run bookkeeping for automatic on/off. It is not persisted: after a
/// relaunch the trigger only acts on sessions that start after that point.
public struct AutoTriggerState: Equatable {
    /// Whether any trigger was running at the previous evaluation.
    public var wasActive = false
    /// Set when a watched tool ran while HeatGuard held sleep prevention. Cleared
    /// on every exit, so the exit prompt needs a fresh run of a watched tool.
    public var ranWhileHeld = false
    /// Set once an enable was attempted for the current active run, so a
    /// cancelled password prompt is not repeated every poll.
    public var attemptedForRun = false

    public init() {}
}

public enum AutoTriggerAction: Equatable {
    case none
    case enable
    case disable
}

public enum AutoTriggerPolicy {
    /// Decides what one poll should do. Enabling needs a rising edge (nothing
    /// running -> something running) so a manual "off" is never overridden while
    /// the trigger keeps running. `.disable` is returned once, on the poll where a
    /// watched tool that ran while sleep prevention was on has exited (no grace
    /// period). A session that no watched tool ran during is never asked about.
    public static func evaluate(active: Bool,
                                sleepDisabled: Bool,
                                state: inout AutoTriggerState) -> AutoTriggerAction {
        if active {
            if !state.wasActive {
                state.attemptedForRun = false
            }
            state.wasActive = true
            if sleepDisabled {
                state.ranWhileHeld = true
            }
            if !sleepDisabled && !state.attemptedForRun {
                state.attemptedForRun = true
                return .enable
            }
            return .none
        }

        let exited = state.wasActive
        let ran = state.ranWhileHeld
        state.wasActive = false
        state.ranWhileHeld = false
        return exited && ran && sleepDisabled ? .disable : .none
    }

    /// Automatic turn-on, the auto-off timer and the exit question all need the complete
    /// passwordless rule at runtime. An unknown state (nil, not checked yet) counts as no rule.
    public static func automationAllowed(ruleState: PasswordlessRuleState?) -> Bool {
        (ruleState ?? .none).canAutomate
    }

    /// The exit question (Prompt B) is offered only when its setting is on, the
    /// passwordless rule covers both directions (so the turn-off cannot prompt for
    /// a password), and HeatGuard itself holds the session.
    public static func exitPromptAllowed(turnOffEnabled: Bool,
                                         ruleState: PasswordlessRuleState,
                                         ownsSession: Bool) -> Bool {
        turnOffEnabled && ruleState.canAutomate && ownsSession
    }

    /// Automatic enable must never start a session that a safety cutoff would
    /// end immediately. Returns a reason string when it must be skipped.
    public static func enableBlocker(thermal: ThermalSeverity,
                                     batteryPercent: Double?,
                                     onAC: Bool,
                                     settings: AppSettings) -> CutoffReason? {
        if thermal >= .serious { return .thermal }
        if settings.turnOffWhenUnplugged && !onAC { return .unplugged }
        if settings.batteryCutoffEnabled, !onAC, let battery = batteryPercent,
           battery <= Double(settings.batteryCutoffPercent) {
            return .battery
        }
        return nil
    }

    /// True when a running process matches a CLI trigger. `ps -axo args=` lines
    /// are passed in; the first token's basename must match, or, for script
    /// launchers (node, bun, python), the second token's basename.
    public static func cliMatches(psArgsOutput: String, names: Set<String>) -> Set<String> {
        var found = Set<String>()
        let launchers: Set<String> = ["node", "bun", "python", "python3", "deno"]
        for line in psArgsOutput.split(whereSeparator: \.isNewline) {
            let tokens = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard let first = tokens.first else { continue }
            let firstBase = (first as NSString).lastPathComponent
            if names.contains(firstBase) { found.insert(firstBase); continue }
            if launchers.contains(firstBase), tokens.count > 1 {
                let secondBase = (tokens[1] as NSString).lastPathComponent
                if names.contains(secondBase) { found.insert(secondBase) }
            }
        }
        return found
    }
}
