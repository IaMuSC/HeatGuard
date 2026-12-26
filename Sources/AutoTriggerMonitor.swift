import Cocoa

/// Polls the watched apps and tools. It is cheap on purpose:
/// - GUI apps: NSWorkspace launch/terminate notifications update a cached flag,
///   so nothing is polled for them.
/// - CLI tools: one `ps -axo args=` call every 20 seconds, run off the main
///   thread by ProcessRunner, with a 5-second timer leeway so the kernel can
///   coalesce the wakeup. The same call gives the watched tools' CPU use for idle detection.
/// A new tick is skipped while the previous `ps` is still running.
final class AutoTriggerMonitor {
    static let pollInterval: TimeInterval = 20

    /// Called on the main queue every tick with whether any trigger is running
    /// the display names of the matches, and their CPU use (nil when unknown).
    private let onTick: (_ active: Bool, _ matches: [String], _ cpuPercent: Double?) -> Void
    private var items: [TriggerItem] = []
    private var guiMatches: [String] = []
    private var guiPIDs: Set<Int32> = []
    private var timer: DispatchSourceTimer?
    private var observers: [NSObjectProtocol] = []
    private var psInFlight = false
    private var cliMatches: [String] = []
    private var cpuPercent: Double?

    init(onTick: @escaping (_ active: Bool, _ matches: [String], _ cpuPercent: Double?) -> Void) {
        self.onTick = onTick
    }

    func update(items: [TriggerItem]) {
        self.items = items
        refreshGUI()
        cliMatches = []
        cpuPercent = nil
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
        var pids = Set<Int32>()
        for item in items {
            guard case .app(let name) = item else { continue }
            let hits = apps.filter { app in
                if app.bundleIdentifier == name { return true }
                return app.localizedName?.caseInsensitiveCompare(name) == .orderedSame
            }
            if !hits.isEmpty { matched.append(name) }
            pids.formUnion(hits.map(\.processIdentifier))
        }
        guiMatches = matched
        guiPIDs = pids
    }

    private func tick() {
        let cliNames = Set(items.compactMap { item -> String? in
            if case .cli(let name) = item { return name }
            return nil
        })
        guard !items.isEmpty else {
            report()
            return
        }
        guard !psInFlight else { return }
        psInFlight = true
        ProcessRunner.run("/bin/ps", ["-axo", "pid=,ppid=,%cpu=,args="], timeout: 5) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.psInFlight = false
                let output = (result?.status == 0) ? (result?.stdout ?? "") : ""
                let found = AutoTriggerPolicy.watchedProcesses(psOutput: output, names: cliNames,
                                                               appPIDs: self.guiPIDs)
                self.cliMatches = Array(found.matches).sorted()
                self.cpuPercent = output.isEmpty ? nil : found.cpuPercent
                self.report()
            }
        }
    }

    private func report() {
        let matches = guiMatches + cliMatches
        onTick(!matches.isEmpty, matches, cpuPercent)
    }
}
