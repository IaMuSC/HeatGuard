import Cocoa

/// Polls the watched apps and tools. It is cheap on purpose:
/// - GUI apps: NSWorkspace launch/terminate notifications update a cached flag,
///   so nothing is polled for them.
/// - CLI tools: one `ps -axo args=` call every 20 seconds, run off the main
///   thread by ProcessRunner, with a 5-second timer leeway so the kernel can
///   coalesce the wakeup.
/// A new tick is skipped while the previous `ps` is still running.
final class AutoTriggerMonitor {
    static let pollInterval: TimeInterval = 20

    /// Called on the main queue every tick with whether any trigger is running
    /// and the display names of the matches.
    private let onTick: (_ active: Bool, _ matches: [String]) -> Void
    private var items: [TriggerItem] = []
    private var guiMatches: [String] = []
    private var timer: DispatchSourceTimer?
    private var observers: [NSObjectProtocol] = []
    private var psInFlight = false
    private var cliMatches: [String] = []

    init(onTick: @escaping (_ active: Bool, _ matches: [String]) -> Void) {
        self.onTick = onTick
    }

    func update(items: [TriggerItem]) {
        self.items = items
        refreshGUI()
        cliMatches = []
    }

    func start() {
        guard timer == nil else { return }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.refreshGUI()
            })
        }
        refreshGUI()
        let source = DispatchSource.makeTimerSource(queue: .main)
        source.schedule(deadline: .now() + 1, repeating: Self.pollInterval, leeway: .seconds(5))
        source.setEventHandler { [weak self] in self?.tick() }
        source.resume()
        timer = source
        tick()
    }

    func stop() {
        timer?.cancel()
        timer = nil
        let center = NSWorkspace.shared.notificationCenter
        observers.forEach { center.removeObserver($0) }
        observers.removeAll()
    }

    private func refreshGUI() {
        let apps = NSWorkspace.shared.runningApplications
        var matched: [String] = []
        for item in items {
            guard case .app(let name) = item else { continue }
            let hit = apps.contains { app in
                if app.bundleIdentifier == name { return true }
                return app.localizedName?.caseInsensitiveCompare(name) == .orderedSame
            }
            if hit { matched.append(name) }
        }
        guiMatches = matched
    }

    private func tick() {
        let cliNames = Set(items.compactMap { item -> String? in
            if case .cli(let name) = item { return name }
            return nil
        })
        guard !cliNames.isEmpty else {
            report()
            return
        }
        guard !psInFlight else { return }
        psInFlight = true
        ProcessRunner.run("/bin/ps", ["-axo", "args="], timeout: 5) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.psInFlight = false
                let output = (result?.status == 0) ? (result?.stdout ?? "") : ""
                self.cliMatches = Array(AutoTriggerPolicy.cliMatches(psArgsOutput: output, names: cliNames)).sorted()
                self.report()
            }
        }
    }

    private func report() {
        let matches = guiMatches + cliMatches
        onTick(!matches.isEmpty, matches)
    }
}
