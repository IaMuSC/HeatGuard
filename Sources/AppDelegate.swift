import Cocoa
import CoreServices
import ServiceManagement
import UserNotifications
import Darwin

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
    private let controller = PowerController(backend: RealPowerBackend(), store: OwnershipStore())
    private let menu = NSMenu()
    private var statusItem: NSStatusItem!
    private var settingsWindow: SettingsWindowController?
    private var aboutWindow: AboutWindowController?
    private var pollTimer: DispatchSourceTimer?
    /// True once the 5-minute auto-off notice has been sent for the current session.
    private var warnedAutoOffSoon = false
    private var signalSources: [DispatchSourceSignal] = []
    private var powerOffObserver: NSObjectProtocol?
    /// nil until the first check finishes. Every change here also drives the controller's
    /// timer gate, so the timer follows an install or removal at once.
    private var ruleStatus: PasswordlessRuleState? {
        didSet {
            controller.automationAllowed = AutoTriggerPolicy.automationAllowed(ruleState: ruleStatus)
            controller.setPasswordlessOffAllowed(ruleStatus?.allowsOff == true)
        }
    }
    /// Desktop widget, created the first time the display mode shows it.
    private var capybaraWidget: CapybaraWidget?
    /// Walk-cycle frame shown next; advanced by `capybaraTimer`.
    private var capybaraFrame = 0
    /// Seconds per walk frame currently running, or nil when the capybara rests.
    private var capybaraInterval: TimeInterval?
    private var capybaraTimer: DispatchSourceTimer?
    /// Phase of the desktop widget's zzz and breathing loop; advanced by `flourishTimer`.
    private var flourishPhase = 0
    /// Ticks of the 40 ms flourish timer since launch; `clockSeconds` is the same time in seconds.
    private var flourishTicks = 0
    private var clockSeconds: Double { Double(flourishTicks) * 0.04 }
    private var flourishTimer: DispatchSourceTimer?
    private enum HoverSource { case menuBar, desktop }
    private var hoverCard: CapybaraHoverCard?
    private var hoverSource: HoverSource?
    /// Read only while the hover card is showing.
    private var topCPU: [TopCPU.Entry] = []
    private var topCPUInFlight = false
    private var menuTopCPU: [TopCPU.Entry] = []
    private var statusHoverTracker: HoverTrackingView?
    private var didAskAboutStaleMarker = false
    private var sampleGate = SampleGate()
    /// A sample still unanswered after this long is abandoned so polling resumes.
    /// It is longer than the worst legitimate sample (pmset, macmon, and a sudo call).
    private static let sampleWatchdogSeconds: TimeInterval = 60
    private var sleepWakeObservers: [NSObjectProtocol] = []
    private var terminationInProgress = false
    private var terminationApproved = false
    /// Set only by the menu's 結束 item. A password prompt during quit is allowed only for this explicit choice.
    private var userRequestedQuit = false
    /// Set when logout, shutdown or restart is known to be underway (power-off notice or quit reason).
    private var systemTerminationNoticed = false
    private var lastPresentedWarning: String?
    private var lastCutoffNotice: CutoffReason?
    private var notificationDelegateInstalled = false
    private var menuIsOpen = false
    /// Set when the menu changed shape while open; applied in menuDidClose.
    private var menuNeedsRebuild = false
    private var triggerMonitor: AutoTriggerMonitor?
    private var triggerState = AutoTriggerState()
    private var lastTriggerMatches: [String] = []
    /// The question window currently on screen (AI detected, or timer expired), if any.
    private var activePrompt: SessionPromptWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Settings.registerDefaults()
        controller.onTimerExpired = { [weak self] in
            DispatchQueue.main.async { self?.presentTimerPrompt() }
        }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.menu = menu
        menu.delegate = self
        if let button = statusItem.button {
            let tracker = HoverTrackingView(frame: button.bounds)
            tracker.autoresizingMask = [.width, .height]
            tracker.onHoverChanged = { [weak self] hovering in
                self?.handleHover(source: .menuBar, hovering: hovering)
            }
            button.addSubview(tracker)
            statusHoverTracker = tracker
        }
        installTerminationSignalHandlers()
        installPowerOffObserver()
        installSleepWakeObservers()
        // The auto-off timer and automation run only with the complete rule, so its
        // state is checked here. The check is asynchronous and does not block launch;
        // until it answers, the timer and automation stay off.
        refreshRuleStatusIfNeeded()
        controller.bootstrap { [weak self] outcome in
            DispatchQueue.main.async {
                guard let self else { return }
                self.updateStatusItem()
                // Take the first readings now (CPU needs two samples), not after the first poll interval.
                self.sampleNow()
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.sampleNow() }
                if outcome == .staleMarker, !self.didAskAboutStaleMarker {
                    self.didAskAboutStaleMarker = true
                    self.askAboutStaleMarker()
                }
            }
        }
        startPollTimer(interval: TimeInterval(Settings.current.sampleIntervalSeconds))
        configureAutoTrigger()
        applyDisplayMode()
        refreshMenu()
        checkForUpdatesAutomatically()
        logStartupMetrics()
    }

    /// A dispatch timer with leeway lets the kernel coalesce this wakeup with
    /// other system activity; a run-loop timer wakes the main thread precisely
    /// on schedule. Main-queue state (menu, notices) still runs on main.
    private func startPollTimer(interval: TimeInterval) {
        pollTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .seconds(5))
        timer.setEventHandler { [weak self] in self?.sampleNow() }
        timer.resume()
        pollTimer = timer
    }

    /// Opt-in startup probe: set HG_STARTUP_METRICS=1 in the app's environment to
    /// print the wall-clock time from process launch to the first ready menu.
    private func logStartupMetrics() {
        guard ProcessInfo.processInfo.environment["HG_STARTUP_METRICS"] != nil else { return }
        let pid = ProcessInfo.processInfo.processIdentifier
        if let started = OwnershipStore.processStartTime(pid: pid) {
            let elapsed = Date().timeIntervalSince1970 - started
            let line = Data("hg process launch to menu ready: \(String(format: "%.3f", elapsed))s\n".utf8)
            FileHandle.standardError.write(line)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if terminationApproved { return .terminateNow }
        guard !terminationInProgress else { return .terminateCancel }
        terminationInProgress = true
        if TerminationPolicy.isSystemTermination(quitReason: currentQuitReason(),
                                                 powerOffNoticed: systemTerminationNoticed) {
            systemTerminationNoticed = true
        }
        // Only the menu's 結束 may ask for the password. Any other quit (Dock, Activity
        // Monitor, an unrecognized logout) restores without a prompt; a failed restore keeps the record.
        let system = systemTerminationNoticed
        let prompt = userRequestedQuit && !system
        controller.restoreIfOwned(for: system ? .logoutOrShutdown : .quit, allowPrompt: prompt) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.reportRestore(result, showDialog: !system)
                self.terminationApproved = true
                NSApp.reply(toApplicationShouldTerminate: true)
            }
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        pollTimer?.cancel()
        capybaraTimer?.cancel()
        if let powerOffObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(powerOffObserver)
        }
        for observer in sleepWakeObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        guard !terminationApproved else { return }
        // Last-resort attempt for termination paths that bypass the normal quit request.
        let system = TerminationPolicy.isSystemTermination(quitReason: currentQuitReason(),
                                                           powerOffNoticed: systemTerminationNoticed)
        controller.restoreIfOwned(for: system ? .logoutOrShutdown : .applicationWillTerminate,
                                  allowPrompt: false) { [weak self] result in
            DispatchQueue.main.async { self?.reportRestore(result, showDialog: false) }
        }
    }

    /// The `keyAEQuitReason` of the quit Apple event being handled, if AppKit supplied one.
    private func currentQuitReason() -> UInt32? {
        guard let reason = NSAppleEventManager.shared().currentAppleEvent?
            .attributeDescriptor(forKeyword: AEKeyword(truncatingIfNeeded: kAEQuitReason)) else { return nil }
        return reason.enumCodeValue
    }

    /// The menu's 結束 item. Marks the quit as the user's own choice, so the restore may ask for the password.
    @objc private func quitFromMenu() {
        userRequestedQuit = true
        NSApp.terminate(nil)
    }

    func menuWillOpen(_ menu: NSMenu) {
        hoverSource = nil
        hoverCard?.hide()
        // Not tracking yet, so a full rebuild is safe here.
        menuTopCPU = readTopCPU()
        rebuildMenu()
        menuIsOpen = true
        refreshRuleStatusIfNeeded()
    }

    func menuDidClose(_ menu: NSMenu) {
        menuIsOpen = false
        if menuNeedsRebuild {
            rebuildMenu()
        }
    }

    private func sampleNow() {
        guard let ticket = sampleGate.begin() else { return }
        // If the sample never answers, free the gate so polling and the auto-off retry continue.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.sampleWatchdogSeconds) { [weak self] in
            guard let self, self.sampleGate.current == ticket else { return }
            self.sampleGate.abandon()
        }
        controller.sampleNow { [weak self] decision in
            DispatchQueue.main.async {
                // A late answer from an abandoned sample is dropped here.
                guard let self, self.sampleGate.finish(ticket) else { return }
                self.handleSampleResult(decision)
                self.warnIfAutoOffSoon()
                // While the menu is closed only the status-bar glyph and
                // tooltip need updating. While it is open the countdown and
                // readings stay live, as they did before.
                if self.menuIsOpen {
                    self.rebuildMenu()
                }
                self.updateStatusItem()
            }
        }
    }

    private func handleSampleResult(_ decision: CutoffDecision?) {
        // The session ended somewhere else (manual off, quit): its question is stale.
        if activePrompt != nil, !controller.ownsSleepDisabled {
            activePrompt?.close()
            activePrompt = nil
        }
        // Safety priority: a safety cutoff (heat, load, battery, unplugged) closes any question at once.
        // The timer is excluded: its own question is what the timer decision opens.
        if let decision, decision.shouldAutoOff, decision.reason != .timer, activePrompt != nil {
            activePrompt?.close()
            activePrompt = nil
        }
        guard let decision else {
            let message = L("error.readState")
            if lastPresentedWarning != message {
                lastPresentedWarning = message
                deliverWarning(message, showDialog: false)
            }
            return
        }

        let state = controller.status()
        if state.warning == nil { lastPresentedWarning = nil }
        if state.pendingAutoOff {
            presentRestoreNeededIfNew()
            return
        }

        guard let reason = decision.reason, lastCutoffNotice != reason else { return }
        lastCutoffNotice = reason
        if !state.reading.sleepDisabled {
            notifyEvent(L("notice.autoOff"), body: reason.localizedDescription)
        } else if !state.ownsSleepDisabled {
            deliverWarning(L("notice.notOwned") + "\n" + L("notice.notOwned.body"), showDialog: false)
        }
    }

    @objc private func toggleSleep() {
        // Turning on without the turn-off rule: the safety cutoffs could not restore sleep.
        // Check the rule first if needed, then warn before anything is turned on.
        if !controller.reading.sleepDisabled {
            guard ruleStatus != nil else {
                SudoersInstaller.state(username: NSUserName()) { [weak self] state in
                    DispatchQueue.main.async {
                        self?.ruleStatus = state
                        self?.toggleSleep()
                    }
                }
                return
            }
            if SafetyRulePolicy.needsManualEnableWarning(ruleState: ruleStatus) {
                switch confirmEnableWithoutRule() {
                case .install:
                    installPasswordlessRule()
                    return
                case .cancel:
                    return
                case .keep:
                    break
                }
            }
        }
        performToggle()
    }

    private enum EnableWithoutRuleChoice { case install, keep, cancel }

    private func confirmEnableWithoutRule() -> EnableWithoutRuleChoice {
        let alert = NSAlert()
        alert.messageText = L("warning.noRule.title")
        alert.informativeText = L("warning.noRule.body")
        alert.alertStyle = .warning
        alert.addButton(withTitle: L("warning.noRule.install"))
        alert.addButton(withTitle: L("warning.noRule.keep"))
        alert.addButton(withTitle: L("button.cancel"))
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .install
        case .alertSecondButtonReturn: return .keep
        default: return .cancel
        }
    }

    private func performToggle() {
        controller.toggle { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .succeeded:
                    if self.controller.ownsSleepDisabled {
                        self.restartTimerOrWarn()
                        self.deliverNotice(L("notice.enabled"), body: "")
                    } else {
                        self.deliverNotice(L("notice.disabled"), body: "")
                    }
                    self.sampleNow()
                case .cancelled:
                    self.showAlert(L("error.cancelled"), style: .informational)
                case .failed(let message):
                    self.deliverWarning(message, showDialog: true)
                }
                self.refreshMenu()
            }
        }
    }

    /// A failed automatic turn-off leaves sleep prevention on with no automatic retry.
    /// The user gets one notification (with a restore action) and a persistent menu line.
    private func presentRestoreNeededIfNew() {
        let state = controller.status()
        guard state.pendingAutoOff, let warning = state.warning, warning != lastPresentedWarning else { return }
        lastPresentedWarning = warning
        deliverNotice(L("warning.attention"), body: warning, category: Self.restoreCategory)
    }

    /// User-initiated restore. Unlike the automatic paths, this may ask for the administrator password.
    @objc private func restoreSleepNow() {
        guard controller.ownsSleepDisabled, controller.reading.sleepDisabled else {
            refreshMenu()
            return
        }
        controller.disableSleep(manual: true, reason: "stop.manual") { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .succeeded:
                    self.lastPresentedWarning = nil
                    self.deliverNotice(L("notice.disabled"), body: "")
                    self.sampleNow()
                case .cancelled:
                    self.showAlert(L("error.cancelled"), style: .informational)
                case .failed(let message):
                    self.deliverWarning(message, showDialog: true)
                }
                self.refreshMenu()
            }
        }
    }

    @objc private func selectCapybaraDisplay(_ sender: NSMenuItem) {
        guard let mode = CapybaraDisplayMode(rawValue: sender.tag) else { return }
        var settings = Settings.current
        settings.capybaraDisplay = mode
        Settings.save(settings)
        applyDisplayMode()
        refreshMenu()
    }

    @objc private func openSettings() {
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController()
            settingsWindow?.onSave = { [weak self] settings in
                guard let self else { return }
                Settings.save(settings)
                self.restartTimerOrWarn()
                self.configureAutoTrigger()
                self.sampleNow()
                self.refreshMenu()
            }
        }
        settingsWindow?.ruleState = ruleStatus ?? .none
        settingsWindow?.detectedAINames = lastTriggerMatches
        settingsWindow?.onCheckForUpdates = { [weak self] in self?.checkForUpdatesNow() }
        settingsWindow?.onInstallRule = { [weak self] in self?.installPasswordlessRule() }
        settingsWindow?.onRemoveRule = { [weak self] in self?.removePasswordlessRule() }
        refreshRuleStatusIfNeeded()
        settingsWindow?.launchAtLogin = SMAppService.mainApp.status == .enabled
        settingsWindow?.onLaunchAtLoginChanged = { [weak self] enabled in self?.setLaunchAtLogin(enabled) }
        settingsWindow?.show()
    }

    /// Removing the rule makes every turn-on and turn-off ask for the password again,
    /// so it is confirmed first.
    @objc private func removePasswordlessRule() {
        let alert = NSAlert()
        alert.messageText = L("rule.remove.title")
        alert.informativeText = L("rule.remove.message", SudoersInstaller.path)
        alert.alertStyle = .warning
        alert.addButton(withTitle: L("rule.remove.action"))
        alert.addButton(withTitle: L("button.cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        SudoersInstaller.uninstall { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .succeeded:
                    self.deliverNotice(L("notice.ruleRemoved"), body: "")
                case .cancelled:
                    self.showAlert(L("error.cancelled"), style: .informational)
                case .failed(let message):
                    self.deliverWarning(message, showDialog: true)
                }
                self.invalidateRuleStatus()
                self.refreshRuleStatusIfNeeded()
                self.refreshMenu()
            }
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            deliverWarning(error.localizedDescription, showDialog: true)
        }
    }

    @objc private func showAbout() {
        if aboutWindow == nil { aboutWindow = AboutWindowController() }
        aboutWindow?.show()
    }

    @objc private func openKofiSponsor() {
        if let url = SponsorLink.kofiDestination { NSWorkspace.shared.open(url) }
    }

    @objc private func openLocalSponsor() {
        if let url = SponsorLink.localDestination { NSWorkspace.shared.open(url) }
    }

    /// Only opens the organization's page. HeatGuard does not collect or route donations.
    @objc private func openCharity() {
        NSWorkspace.shared.open(CharityLink.url)
    }

    /// Automatic check: at most once a day, silent unless a newer release exists,
    /// and one notification per version. The notification only opens the release page.
    private func checkForUpdatesAutomatically() {
        guard Settings.current.autoUpdateCheckEnabled else { return }
        let now = Date()
        guard UpdateChecker.isDue(now: now, lastCheck: UpdateChecker.lastCheckDate) else { return }
        UpdateChecker.lastCheckDate = now
        UpdateChecker.fetchLatest(currentVersion: UpdateChecker.currentVersion) { [weak self] outcome in
            DispatchQueue.main.async {
                guard let self, Settings.current.notificationsEnabled,
                      case let .updateAvailable(version, pageURL, _, _) = outcome,
                      UpdateChecker.notifiedVersion != version else { return }
                UpdateChecker.notifiedVersion = version
                self.deliverNotice(L("update.available.title", version), body: L("update.available.body"),
                                   openURL: pageURL)
            }
        }
    }

    /// Downloads and checks the release, then asks before replacing the running app.
    /// Refuses while HeatGuard holds sleep off, so a restart never leaves the Mac awake by accident.
    private func startInAppUpdate(version: String, zipURL: URL, sumsURL: URL) {
        guard !controller.reading.sleepDisabled else {
            showAlert(L("update.install.sleepOn"), style: .warning)
            return
        }
        UpdateInstaller.prepare(version: version, zipURL: zipURL, sumsURL: sumsURL) { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                self.showAlert(L("update.install.failed", self.updateReason(error)), style: .critical)
            case .success(let app):
                self.confirmAndReplace(app, version: version)
            }
        }
    }

    private func confirmAndReplace(_ app: URL, version: String) {
        let alert = NSAlert()
        alert.messageText = L("update.install.confirm.title", version)
        alert.informativeText = L("update.install.confirm.body")
        alert.alertStyle = .informational
        alert.addButton(withTitle: L("update.install.confirm.action"))
        alert.addButton(withTitle: L("button.cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard !controller.reading.sleepDisabled else {
            showAlert(L("update.install.sleepOn"), style: .warning)
            return
        }
        do {
            try UpdateInstaller.replace(with: app)
        } catch let error as UpdateInstaller.InstallError {
            showAlert(L("update.install.failed", updateReason(error)), style: .critical)
            return
        } catch {
            showAlert(L("update.install.failed", updateReason(.replace)), style: .critical)
            return
        }
        UpdateInstaller.relaunch(Bundle.main.bundleURL)
        NSApp.terminate(nil)
    }

    private func updateReason(_ error: UpdateInstaller.InstallError) -> String {
        switch error {
        case .network: return L("update.reason.network")
        case .integrity: return L("update.reason.integrity")
        case .notWritable: return L("update.reason.permission")
        case .replace: return L("update.reason.replace")
        }
    }

    /// Manual check from the menu. Always runs; failures are reported, not hidden.
    @objc private func checkForUpdatesNow() {
        UpdateChecker.fetchLatest(currentVersion: UpdateChecker.currentVersion) { [weak self] outcome in
            DispatchQueue.main.async {
                guard let self else { return }
                // Triggered from Settings, so bring the app forward so the result alert is in front.
                NSApp.activate(ignoringOtherApps: true)
                switch outcome {
                case let .updateAvailable(version, pageURL, zipURL, sumsURL):
                    UpdateChecker.notifiedVersion = version
                    let installable = zipURL != nil && sumsURL != nil
                    let alert = NSAlert()
                    alert.messageText = L("update.available.title", version)
                    alert.informativeText = L(installable ? "update.available.installBody" : "update.available.body")
                    alert.alertStyle = .informational
                    if installable { alert.addButton(withTitle: L("update.install.action")) }
                    alert.addButton(withTitle: L("update.openPage"))
                    alert.addButton(withTitle: L("button.cancel"))
                    let response = alert.runModal()
                    if installable, response == .alertFirstButtonReturn, let zipURL, let sumsURL {
                        self.startInAppUpdate(version: version, zipURL: zipURL, sumsURL: sumsURL)
                    } else if response == (installable ? .alertSecondButtonReturn : .alertFirstButtonReturn) {
                        NSWorkspace.shared.open(pageURL)
                    }
                case .upToDate:
                    self.showAlert(L("update.upToDate", UpdateChecker.currentVersion), style: .informational)
                case .unavailable:
                    self.showAlert(L("update.unavailable"), style: .informational)
                }
            }
        }
    }

    /// Installs or upgrades the rule. Only the explicit 安裝/升級 button reaches this.
    /// The explanation (what the rule allows, what happens without it) always comes first,
    /// and Cancel stops before the administrator password dialog.
    private func installPasswordlessRule() {
        guard let rule = SudoersInstaller.rule(username: NSUserName()) else {
            deliverWarning(L("error.ruleValidation"), showDialog: true)
            return
        }
        // 1.1.x installed a rule that only allowed turn-off. Offer the upgrade
        // explicitly instead of silently failing to install a different rule.
        let upgradeNeeded = ruleStatus?.needsUpgrade == true
        let alert = NSAlert()
        if upgradeNeeded {
            alert.messageText = L("rule.upgrade.title")
            alert.informativeText = L("rule.upgrade.message", SudoersInstaller.path, rule, SudoersInstaller.path)
                + "\n\n" + L("rule.without")
            alert.addButton(withTitle: L("rule.upgrade.action"))
        } else {
            alert.messageText = L("rule.explain.title")
            alert.informativeText = L("rule.explain.message", SudoersInstaller.path, rule) + "\n\n" + L("rule.without")
            alert.addButton(withTitle: L("rule.explain.action"))
        }
        alert.alertStyle = .warning
        alert.addButton(withTitle: L("button.cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        SudoersInstaller.install(username: NSUserName()) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .succeeded:
                    let notice = self.ruleStatus?.needsUpgrade == true ? L("notice.ruleUpgraded") : L("notice.ruleInstalled")
                    self.deliverNotice(notice, body: "")
                case .cancelled:
                    self.showAlert(L("error.cancelled"), style: .informational)
                case .failed(let message):
                    self.deliverWarning(message, showDialog: true)
                }
                self.invalidateRuleStatus()
                self.refreshRuleStatusIfNeeded()
                self.refreshMenu()
            }
        }
    }

    /// The sudoers check spawns `sudo -n -l`. Those are only needed to relabel a
    /// menu item, so they run when the menu opens and are then cached until an
    /// explicit invalidate (after an install, or at launch).
    private func refreshRuleStatusIfNeeded() {
        guard ruleStatus == nil else { return }
        SudoersInstaller.state(username: NSUserName()) { [weak self] state in
            DispatchQueue.main.async {
                guard let self else { return }
                self.ruleStatus = state
                self.settingsWindow?.ruleState = state
                self.rebuildMenu()
            }
        }
    }

    private func invalidateRuleStatus() {
        ruleStatus = nil
    }

    // MARK: - Automatic on/off for watched apps and tools

    private func configureAutoTrigger() {
        let settings = Settings.current
        guard settings.autoTriggerEnabled || settings.autoTriggerTurnOff else {
            // Turning the feature off stops watching. The current session, if any,
            // stays as it is and is no longer switched off automatically.
            triggerMonitor?.stop()
            triggerMonitor = nil
            triggerState = AutoTriggerState()
            lastTriggerMatches = []
            return
        }
        // Automation and the exit question both need the rule state, so check it once when watching starts.
        refreshRuleStatusIfNeeded()
        if triggerMonitor == nil {
            triggerMonitor = AutoTriggerMonitor { [weak self] active, matches in
                self?.handleTrigger(active: active, matches: matches)
            }
        }
        triggerMonitor?.update(items: settings.autoTriggerItems.compactMap(TriggerItem.parse))
        triggerMonitor?.start()
    }

    private func handleTrigger(active: Bool, matches: [String]) {
        let settings = Settings.current
        guard settings.autoTriggerEnabled || settings.autoTriggerTurnOff else { return }
        lastTriggerMatches = matches
        let action = AutoTriggerPolicy.evaluate(active: active,
                                                sleepDisabled: controller.reading.sleepDisabled,
                                                state: &triggerState)
        switch action {
        case .none: break
        case .enable:
            guard settings.autoTriggerEnabled else { break }
            if AutoTriggerPolicy.automationAllowed(ruleState: ruleStatus) {
                beginAutoEnable(matches: matches)
            } else {
                // Not attempted and not reported: without the complete rule automatic
                // turn-on is off. Keep the attempt open so it runs once the rule is known.
                triggerState.attemptedForRun = false
            }
        case .disable:
            // A watched tool that ran during this session has exited. Asks instead of turning off.
            presentExitPromptIfAllowed()
        }
    }

    /// Automatic turn-on never prompts (`allowPrompt: false`). Without the passwordless
    /// rule it reports the failure instead. It runs at most once per trigger run, so a
    /// failure is not retried within the same run.
    private func beginAutoEnable(matches: [String]) {
        let reading = controller.reading
        if let blocker = AutoTriggerPolicy.enableBlocker(thermal: reading.thermal,
                                                         batteryPercent: reading.batteryPercent,
                                                         onAC: reading.onAC,
                                                         settings: Settings.current) {
            notifyEvent(L("auto.skipped"), body: blocker.localizedDescription)
            return
        }
        // Unattended: never a password prompt. Without a rule that covers
        // turn-on this fails and is reported instead of prompting in the background.
        controller.enableSleep(allowPrompt: false) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .succeeded:
                    self.notifyEvent(L("auto.on"), body: L("auto.on.body", matches.joined(separator: ", ")))
                    self.sampleNow()
                case .cancelled:
                    // Not reachable with allowPrompt false; reported like any other failure.
                    self.deliverWarning(L("error.cancelled"), showDialog: false)
                case .failed(let message):
                    self.deliverWarning(message, showDialog: false)
                }
                self.refreshMenu()
            }
        }
    }

    /// Prompt B: a watched tool that ran during this session has exited. It is asked only
    /// when the setting is on, the passwordless rule can turn sleep off without a password,
    /// and HeatGuard holds the session. One window at a time: if another question is
    /// already on screen, this one is dropped (the next watched-tool run can ask again).
    private func presentExitPromptIfAllowed() {
        guard activePrompt == nil,
              AutoTriggerPolicy.exitPromptAllowed(turnOffEnabled: Settings.current.autoTriggerTurnOff,
                                                  ruleState: ruleStatus ?? .none,
                                                  ownsSession: controller.ownsSleepDisabled) else { return }
        notifyEvent(L("prompt.exit.title"), body: L("notice.aiExited.body"))
        let prompt = SessionPromptWindow(kind: .aiExited) { [weak self] result in
            DispatchQueue.main.async { self?.handlePromptResult(result, fromTimer: false) }
        }
        activePrompt = prompt
        prompt.show()
    }

    /// Prompt A: the auto-off timer ran out. Sleep stays on while the question is open.
    /// This question has priority: an exit question (Prompt B) on screen is closed without
    /// an answer, and a timer question already on screen is not repeated.
    private func presentTimerPrompt() {
        if let current = activePrompt {
            guard !current.isTimerExpired else { return }
            current.close()
            activePrompt = nil
        }
        guard controller.ownsSleepDisabled else { return }
        notifyEvent(L("notice.timerExpired.title"), body: L("notice.timerExpired.body"))
        let names = lastTriggerMatches.isEmpty ? nil : lastTriggerMatches.joined(separator: ", ")
        let prompt = SessionPromptWindow(kind: .timerExpired(aiNames: names)) { [weak self] result in
            DispatchQueue.main.async { self?.handlePromptResult(result, fromTimer: true) }
        }
        activePrompt = prompt
        prompt.show()
    }

    /// `fromTimer` tells Prompt A (timer) from Prompt B (AI exited). Prompt B has no extend choice.
    /// Unanswered, closed, or timed-out prompts turn sleep prevention off; only the password-free
    /// automatic path runs for them.
    private func handlePromptResult(_ result: SessionPromptWindow.Result, fromTimer: Bool) {
        activePrompt = nil
        switch result {
        case .extend(let minutes):
            if !controller.extendAutoOff(minutes: minutes) {
                deliverWarning(controller.lastWarning ?? L("error.timerSave", ""), showDialog: true)
            }
            warnedAutoOffSoon = false
            updateStatusItem()
        case .suspendTimer:
            controller.suspendAutoOff()
            deliverNotice(L("prompt.suspended.notice"), body: L("prompt.suspended.body"))
            warnedAutoOffSoon = false
            updateStatusItem()
        case .stopNow:
            // The user picked this, so it may ask for the password like any manual change.
            stopFromPrompt(manual: true,
                           reason: fromTimer ? "stop.manual" : "stop.autoTrigger",
                           notice: (L("notice.disabled"), ""))
        case .keep:
            break
        case .dismissed:
            if fromTimer {
                turnOffAfterTimer()
            } else {
                stopFromPrompt(manual: false, reason: "stop.autoTrigger",
                               notice: (L("auto.off"), L("auto.off.body")))
            }
        }
        refreshMenu()
    }

    private func turnOffAfterTimer() {
        stopFromPrompt(manual: false, reason: CutoffReason.timer.stopKey,
                       notice: (L("notice.autoOff"), CutoffReason.timer.localizedDescription))
    }

    /// Turns sleep prevention off on behalf of a prompt. An unanswered prompt is automatic
    /// (`manual: false`) and never asks for a password; a failure keeps the restore prompt.
    private func stopFromPrompt(manual: Bool, reason: String, notice: (title: String, body: String)) {
        guard controller.ownsSleepDisabled else { return }
        controller.disableSleep(manual: manual, reason: reason) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .succeeded:
                    if manual {
                        self.deliverNotice(notice.title, body: notice.body)
                    } else {
                        self.notifyEvent(notice.title, body: notice.body)
                    }
                    self.sampleNow()
                case .cancelled:
                    if manual {
                        self.showAlert(L("error.cancelled"), style: .informational)
                    } else {
                        self.deliverWarning(L("error.cancelled"), showDialog: false)
                    }
                case .failed(let message):
                    if manual {
                        self.deliverWarning(message, showDialog: true)
                    } else {
                        self.presentRestoreNeededIfNew()
                    }
                }
                self.refreshMenu()
            }
        }
    }

    /// Event notices (automatic on/off, safety cutoffs, timer) follow the
    /// Settings switch. Failures are always shown through `deliverWarning`.
    private func notifyEvent(_ title: String, body: String) {
        guard Settings.current.notificationsEnabled else { return }
        deliverNotice(title, body: body)
    }

    /// One notice when the auto-off timer has 5 minutes left. Re-arms once the
    /// timer is extended or sleep is no longer held by HeatGuard.
    private func warnIfAutoOffSoon() {
        guard let remaining = controller.autoOffRemainingSeconds(), remaining > 0 else {
            warnedAutoOffSoon = false
            return
        }
        if remaining <= 300 {
            if !warnedAutoOffSoon {
                warnedAutoOffSoon = true
                notifyEvent(L("notice.autoOffSoon.title"), body: L("notice.autoOffSoon.body"))
            }
        } else {
            warnedAutoOffSoon = false
        }
    }

    @objc private func extendAutoOffNow() {
        if !controller.extendAutoOff(minutes: 60) {
            deliverWarning(controller.lastWarning ?? L("error.timerSave", ""), showDialog: true)
        }
        // Remaining time now exceeds 5 minutes, so the warning re-arms right away.
        warnIfAutoOffSoon()
        updateStatusItem()
    }

    private func restartTimerOrWarn() {
        guard !controller.restartAutoOffTimer() else { return }
        deliverWarning(controller.lastWarning ?? L("error.timerSave", ""), showDialog: true)
    }

    private func askAboutStaleMarker() {
        let alert = NSAlert()
        alert.messageText = L("notice.stale")
        alert.informativeText = L("notice.stale.body")
        alert.alertStyle = .warning
        alert.addButton(withTitle: L("button.turnOffNow"))
        alert.addButton(withTitle: L("button.keepAdopt"))
        alert.addButton(withTitle: L("button.doNothing"))
        let response = alert.runModal()
        let choice: PowerController.StaleChoice
        switch response {
        case .alertFirstButtonReturn: choice = .turnOffNow
        case .alertSecondButtonReturn: choice = .keepAndAdopt
        default: choice = .leaveForNow
        }
        controller.resolveStaleMarker(choice) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .succeeded:
                    if choice == .keepAndAdopt { self.deliverNotice(L("notice.adopted"), body: "") }
                    self.sampleNow()
                case .cancelled:
                    self.showAlert(L("error.cancelled"), style: .informational)
                case .failed(let message):
                    self.deliverWarning(message, showDialog: true)
                }
                self.refreshMenu()
            }
        }
    }

    /// Sleep and wake both clear the cutoff counters, so readings from before sleep
    /// cannot trigger a cutoff right after wake. Wake then takes a fresh sample.
    private func installSleepWakeObservers() {
        let center = NSWorkspace.shared.notificationCenter
        sleepWakeObservers.append(center.addObserver(forName: NSWorkspace.willSleepNotification,
                                                     object: nil, queue: .main) { [weak self] _ in
            self?.resetSafetyAfterSleepCycle(takeSample: false)
        })
        sleepWakeObservers.append(center.addObserver(forName: NSWorkspace.didWakeNotification,
                                                     object: nil, queue: .main) { [weak self] _ in
            self?.resetSafetyAfterSleepCycle(takeSample: true)
        })
    }

    private func resetSafetyAfterSleepCycle(takeSample: Bool) {
        controller.resetAfterSleep()
        // Any sample in flight predates the sleep; drop it so the fresh one is not blocked.
        sampleGate.abandon()
        if takeSample { sampleNow() }
    }

    private func installTerminationSignalHandlers() {
        for number in [SIGINT, SIGTERM, SIGHUP] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .global(qos: .utility))
            source.setEventHandler { [weak self] in self?.restoreAfterSignal() }
            source.resume()
            signalSources.append(source)
        }
    }

    /// Runs while the system or the user is terminating us, so it never prompts and never
    /// shows a modal dialog. A failed restore keeps the ownership record, and the next
    /// launch finds it as a stale marker and asks there.
    private func restoreAfterSignal() {
        controller.restoreIfOwned(for: .signal, allowPrompt: false) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.reportRestore(result, showDialog: false)
                self.terminationApproved = true
                NSApp.terminate(nil)
            }
        }
    }

    private func installPowerOffObserver() {
        powerOffObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willPowerOffNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            // Logout and shutdown must not wait on a password dialog: no prompt, no modal alert.
            self?.systemTerminationNoticed = true
            self?.controller.restoreIfOwned(for: .logoutOrShutdown, allowPrompt: false) { [weak self] result in
                DispatchQueue.main.async { self?.reportRestore(result, showDialog: false) }
            }
        }
    }

    private func reportRestore(_ result: SetResult, showDialog: Bool) {
        switch result {
        case .failed(let message): deliverWarning(L("warning.restoreFailed") + ": " + message, showDialog: showDialog)
        case .cancelled: deliverWarning(L("warning.restoreFailed.body"), showDialog: showDialog)
        case .succeeded: break
        }
        refreshMenu()
    }

    /// `UNUserNotificationCenter.current()` opens an XPC connection to
    /// usernotificationsd the first time it is touched. Deferring it keeps that
    /// connection (and its threads) out of launch for the common case where
    /// nothing ever needs to notify.
    private func installNotificationDelegateIfNeeded() {
        guard !notificationDelegateInstalled else { return }
        notificationDelegateInstalled = true
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let restore = UNNotificationAction(identifier: Self.restoreActionID,
                                           title: L("notice.restoreNow.action"), options: [])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.restoreCategory, actions: [restore],
                                   intentIdentifiers: [], options: [])
        ])
    }

    static let restoreCategory = "heatguard.restoreNeeded"
    static let restoreActionID = "heatguard.restoreNow"
    static let openURLKey = "openURL"

    private func deliverNotice(_ title: String, body: String, category: String? = nil, openURL: URL? = nil) {
        installNotificationDelegateIfNeeded()
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            let enqueue = {
                let content = UNMutableNotificationContent()
                content.title = title
                content.body = body
                content.sound = .default
                if let category { content.categoryIdentifier = category }
                if let openURL { content.userInfo = [Self.openURLKey: openURL.absoluteString] }
                let request = UNNotificationRequest(identifier: UUID().uuidString,
                                                    content: content,
                                                    trigger: nil)
                center.add(request)
            }
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                enqueue()
            case .notDetermined:
                center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                    if granted { enqueue() }
                }
            case .denied:
                break
            @unknown default:
                break
            }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let content = response.notification.request.content
        switch response.actionIdentifier {
        case Self.restoreActionID:
            DispatchQueue.main.async { self.restoreSleepNow() }
        case UNNotificationDefaultActionIdentifier:
            if let text = content.userInfo[Self.openURLKey] as? String, let url = URL(string: text) {
                NSWorkspace.shared.open(url)
            }
        default:
            break
        }
        completionHandler()
    }

    private func deliverWarning(_ message: String, showDialog: Bool) {
        deliverNotice(L("warning.attention"), body: message)
        if showDialog { showAlert(message, style: .critical) }
    }

    private func showAlert(_ message: String, style: NSAlert.Style) {
        let alert = NSAlert()
        alert.messageText = message
        alert.alertStyle = style
        alert.addButton(withTitle: L("button.ok"))
        alert.runModal()
    }

    /// Updates the status-bar glyph, badge, and tooltip.
    ///
    /// Called on every state change (bootstrap, every sample, every
    /// enable/disable completion), whether or not the menu is open. The glyph is
    /// derived from state via `StatusIcon`, so the "off" cup cannot linger after
    /// turn-on just because the menu body was not rebuilt.
    private func updateStatusItem() {
        let state = controller.status()
        let appearance = StatusIcon.appearance(for: state)
        let settings = Settings.current
        let drops = CapybaraModel.sweatDrops(temperatureC: state.temperatureC,
                                             yellow: settings.yellowTemperature,
                                             red: settings.redTemperature)
        applyCapybara(sleeping: !state.sleepPrevented, sweatDrops: drops,
                      interval: CapybaraModel.frameInterval(sleepDisabled: state.sleepPrevented,
                                                            cpuBusy: state.cpuBusy))
        if let button = statusItem?.button {
            button.title = appearance.badge
        }
        if hoverCard?.isVisible == true {
            hoverCard?.update(info: makeHoverInfo())
            refreshTopCPU()
        }
    }

    /// Shows or hides the menu-bar item and the desktop widget to match the chosen display mode.
    private func applyDisplayMode() {
        let mode = Settings.current.capybaraDisplay
        statusItem?.isVisible = mode.showsMenuBar
        if mode.showsDesktop {
            if capybaraWidget == nil {
                let widget = CapybaraWidget(menu: menu)
                widget.setHoverHandler { [weak self] hovering in
                    self?.handleHover(source: .desktop, hovering: hovering)
                }
                capybaraWidget = widget
            }
            capybaraWidget?.show()
            startFlourishTimer()
        } else {
            if hoverSource == .desktop {
                hoverSource = nil
                hoverCard?.hide()
            }
            capybaraWidget?.hide()
            stopFlourishTimer()
        }
        updateStatusItem()
    }

    /// Drives the desktop widget's small loops (zzz floating, breathing) at a fixed rate,
    /// independent of the walk timer, which only runs while the capybara is awake.
    private func startFlourishTimer() {
        guard flourishTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 0.04, repeating: 0.04, leeway: .milliseconds(10))
        timer.setEventHandler { [weak self] in self?.advanceFlourish() }
        timer.resume()
        flourishTimer = timer
    }

    private func stopFlourishTimer() {
        flourishTimer?.cancel()
        flourishTimer = nil
    }

    private func advanceFlourish() {
        flourishPhase = (flourishPhase + 1) % CapybaraIcon.phaseCount
        flourishTicks += 1
        let state = controller.status()
        let settings = Settings.current
        let drops = CapybaraModel.sweatDrops(temperatureC: state.temperatureC,
                                             yellow: settings.yellowTemperature,
                                             red: settings.redTemperature)
        let frame = capybaraInterval == nil ? 0 : capybaraFrame
        capybaraWidget?.update(CapybaraIcon.image(frame: frame, sweatDrops: drops,
                                                  sleeping: !state.sleepPrevented,
                                                  style: .desktop, phase: flourishPhase,
                                                  cpuBusy: state.cpuBusy ?? 0, clock: clockSeconds))
    }

    /// Shows the capybara pose for the current state on each surface the user chose,
    /// and keeps the walk timer in step with CPU load. The timer restarts only when the
    /// pace changes noticeably, so a steady load does not reset the walk cycle every sample.
    private func applyCapybara(sleeping: Bool, sweatDrops: Int, interval: TimeInterval?) {
        let changedPace: Bool
        switch (capybaraInterval, interval) {
        case (nil, nil): changedPace = false
        case let (old?, new?): changedPace = abs(old - new) > 0.02
        default: changedPace = true
        }
        if changedPace {
            capybaraTimer?.cancel()
            capybaraTimer = nil
            capybaraInterval = interval
            if let interval {
                let timer = DispatchSource.makeTimerSource(queue: .main)
                timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(20))
                timer.setEventHandler { [weak self] in self?.advanceCapybara() }
                timer.resume()
                capybaraTimer = timer
            }
        }
        let frame = interval == nil ? 0 : capybaraFrame
        let mode = Settings.current.capybaraDisplay
        if mode.showsMenuBar, let button = statusItem?.button {
            button.image = CapybaraIcon.image(frame: frame, sweatDrops: sweatDrops,
                                              sleeping: sleeping, style: .menuBar,
                                              cpuBusy: controller.status().cpuBusy ?? 0)
        }
        if mode.showsDesktop, let widget = capybaraWidget {
            widget.update(CapybaraIcon.image(frame: frame, sweatDrops: sweatDrops,
                                             sleeping: sleeping, style: .desktop,
                                             phase: flourishPhase,
                                             cpuBusy: controller.status().cpuBusy ?? 0,
                                             clock: clockSeconds))
        }
    }

    private func advanceCapybara() {
        capybaraFrame = (capybaraFrame + 1) % CapybaraModel.frameCount
        guard let interval = capybaraInterval else { return }
        let state = controller.status()
        let drops = CapybaraModel.sweatDrops(temperatureC: state.temperatureC,
                                             yellow: Settings.current.yellowTemperature,
                                             red: Settings.current.redTemperature)
        applyCapybara(sleeping: !state.sleepPrevented, sweatDrops: drops, interval: interval)
    }

    private func refreshMenu() {
        updateStatusItem()
        rebuildMenu()
    }

    private func rebuildMenu() {
        guard statusItem != nil else { return }
        let state = controller.status()

        var items: [NSMenuItem] = []
        items.append(disabledItem(statusTitle(state: state)))
        if state.sleepPrevented {
            items.append(.separator())
            items.append(disabledItem(state.cpuBusy.map { L("menu.monitor.cpu", String(Int($0.rounded()))) }
                                      ?? L("menu.monitor.cpu", "—")))
            if let temperature = state.temperatureC {
                items.append(disabledItem(L("menu.monitor.temp", String(format: "%.1f°C", temperature))))
            } else {
                items.append(disabledItem(L("menu.monitor.tempUnavailable")))
            }
            items.append(disabledItem(L("menu.monitor.thermal", state.reading.thermal.title)))
            let powerText: String
            if let battery = state.reading.batteryPercent {
                powerText = L("menu.monitor.battery", String(Int(battery.rounded()))) + "% · "
                    + L(state.reading.onAC ? "menu.monitor.powerAC" : "menu.monitor.powerBattery")
            } else {
                powerText = L(state.reading.onAC ? "menu.monitor.powerAC" : "menu.monitor.powerUnknown")
            }
            items.append(disabledItem(powerText))
        }

        if let warning = state.warning {
            items.append(disabledItem(warning))
        }
        if SafetyRulePolicy.showsCutoffsDisabledNotice(sleepPrevented: state.sleepPrevented, ruleState: ruleStatus) {
            items.append(disabledItem(L("menu.noRuleNotice")))
        }
        if Settings.current.autoTriggerEnabled || Settings.current.autoTriggerTurnOff {
            let line = lastTriggerMatches.isEmpty
                ? L("auto.menu.idle")
                : L("auto.menu.active", lastTriggerMatches.joined(separator: ", "))
            items.append(disabledItem(line))
        }
        items.append(.separator())
        let toggle = NSMenuItem(title: L(state.sleepPrevented ? "menu.toggle.disable" : "menu.toggle.enable"),
                                action: #selector(toggleSleep), keyEquivalent: "t")
        toggle.target = self
        items.append(toggle)
        if state.sleepPrevented, controller.autoOffRemainingSeconds() != nil {
            let extend = NSMenuItem(title: L("menu.extendOneHour"), action: #selector(extendAutoOffNow), keyEquivalent: "")
            extend.target = self
            items.append(extend)
        }
        if state.pendingAutoOff {
            let restore = NSMenuItem(title: L("menu.restoreNow"), action: #selector(restoreSleepNow), keyEquivalent: "")
            restore.target = self
            items.append(restore)
        }


        if !menuTopCPU.isEmpty {
            items.append(disabledItem(L("menu.topCPU")))
            for entry in menuTopCPU {
                let title = "\(entry.name)  \(String(format: "%.1f%%", entry.percent))"
                if entry.isSystem {
                    items.append(disabledItem(title))
                } else {
                    let item = NSMenuItem(title: title, action: #selector(confirmCloseTopCPU(_:)), keyEquivalent: "")
                    item.target = self
                    item.representedObject = entry
                    items.append(item)
                }
            }
            items.append(.separator())
        }

        let displayItem = NSMenuItem(title: L("capybara.display"), action: nil, keyEquivalent: "")
        let displayMenu = NSMenu()
        for mode in CapybaraDisplayMode.allCases {
            let item = NSMenuItem(title: L(mode.localizationKey), action: #selector(selectCapybaraDisplay(_:)), keyEquivalent: "")
            item.target = self
            item.tag = mode.rawValue
            if Settings.current.capybaraDisplay == mode { item.state = .on }
            displayMenu.addItem(item)
        }
        displayItem.submenu = displayMenu
        items.append(displayItem)

        let settings = NSMenuItem(title: L("menu.settings"), action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        items.append(settings)
        let about = NSMenuItem(title: L("menu.about"), action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        items.append(about)
        // Each sponsor entry exists only while its Info.plist URL is a real destination.
        if let kofi = SponsorLink.kofiDestination {
            let item = NSMenuItem(title: L("menu.sponsor.kofi"), action: #selector(openKofiSponsor), keyEquivalent: "")
            item.target = self
            item.toolTip = kofi.absoluteString
            items.append(item)
        }
        if let local = SponsorLink.localDestination {
            let item = NSMenuItem(title: L("menu.sponsor.local"), action: #selector(openLocalSponsor), keyEquivalent: "")
            item.target = self
            item.toolTip = local.absoluteString
            items.append(item)
        }
        let charity = NSMenuItem(title: L("menu.charity"), action: #selector(openCharity), keyEquivalent: "")
        charity.target = self
        charity.toolTip = CharityLink.url.absoluteString
        items.append(charity)
        items.append(.separator())
        let quit = NSMenuItem(title: L("menu.quit"), action: #selector(quitFromMenu), keyEquivalent: "q")
        quit.target = self
        items.append(quit)

        applyMenuItems(items)
    }

    /// Applies a freshly built item list. Structural changes happen only while the
    /// menu is closed; an open menu gets in-place text and state updates, or waits.
    private func applyMenuItems(_ items: [NSMenuItem]) {
        let currentKeys = menu.items.map(Self.menuKey)
        let newKeys = items.map(Self.menuKey)
        switch MenuUpdatePolicy.decide(menuIsOpen: menuIsOpen, currentKeys: currentKeys, newKeys: newKeys) {
        case .replaceItems:
            menuNeedsRebuild = false
            menu.removeAllItems()
            for item in items { menu.addItem(item) }
        case .updateInPlace:
            menuNeedsRebuild = false
            for (existing, fresh) in zip(menu.items, items) where !existing.isSeparatorItem {
                existing.title = fresh.title
                existing.isEnabled = fresh.isEnabled
                existing.state = fresh.state
                existing.toolTip = fresh.toolTip
                if let existingSub = existing.submenu, let freshSub = fresh.submenu {
                    for (old, new) in zip(existingSub.items, freshSub.items) {
                        old.state = new.state
                    }
                }
            }
        case .deferUntilClosed:
            menuNeedsRebuild = true
        }
    }

    private static func menuKey(_ item: NSMenuItem) -> String {
        MenuUpdatePolicy.key(isSeparator: item.isSeparatorItem,
                             action: item.action.map { NSStringFromSelector($0) },
                             submenuItemCount: item.submenu?.items.count)
    }

    /// One line for every sleep-prevention state. The timer wins over AI auto-off when both
    /// are on. AI auto-off counts only with the complete passwordless rule, as it does at runtime.
    private func statusTitle(state: PowerStatus) -> String {
        guard state.available else { return L("menu.status.unavailable") }
        if !state.reading.sleepDisabled { return L("menu.status.disabled") }
        if let seconds = controller.autoOffRemainingSeconds() {
            return L("menu.status.activeTimer", remainingText(seconds))
        }
        if Settings.current.autoTriggerTurnOff && controller.automationAllowed {
            let names = lastTriggerMatches.isEmpty ? L("menu.status.aiGeneric") : lastTriggerMatches.joined(separator: ", ")
            return L("menu.status.activeAI", names)
        }
        return L("menu.status.active")
    }

    private func disabledItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    /// "1h 30m" in English, with the matching unit words in zh, ja and ko.
    private func remainingText(_ seconds: Int) -> String {
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        switch LocalizationTable.currentLanguageName {
        case "zh-Hant": return hours > 0 ? "\(hours) 小時 \(minutes) 分" : "\(minutes) 分"
        case "ja": return hours > 0 ? "\(hours)時間\(minutes)分" : "\(minutes)分"
        case "ko": return hours > 0 ? "\(hours)시간 \(minutes)분" : "\(minutes)분"
        default: return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
        }
    }

    private func handleHover(source: HoverSource, hovering: Bool) {
        if hovering {
            guard !menuIsOpen else { return }
            topCPU = []
            showHoverCard(source: source)
            refreshTopCPU()
        } else if hoverSource == source {
            hoverSource = nil
            hoverCard?.hide()
        }
    }

    private func refreshTopCPU() {
        guard !topCPUInFlight else { return }
        topCPUInFlight = true
        ProcessRunner.run("/bin/ps", TopCPU.psArguments) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.topCPUInFlight = false
                guard let result, result.status == 0,
                      let source = self.hoverSource, self.hoverCard?.isVisible == true else { return }
                self.topCPU = self.parseTopCPU(result.stdout)
                // Shown again, not just updated, so the card is resized for the names.
                self.showHoverCard(source: source)
            }
        }
    }

    private func parseTopCPU(_ output: String) -> [TopCPU.Entry] {
        TopCPU.parse(psOutput: output, cores: ProcessInfo.processInfo.activeProcessorCount,
                     userID: getuid(), ownPID: getpid())
    }

    /// Read once as the menu opens, so the rows cannot change under the pointer.
    private func readTopCPU() -> [TopCPU.Entry] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = TopCPU.psArguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return parseTopCPU(String(decoding: data, as: UTF8.self))
    }

    /// Every close asks first. Cancel is the default button.
    @objc private func confirmCloseTopCPU(_ sender: NSMenuItem) {
        guard let entry = sender.representedObject as? TopCPU.Entry else { return }
        let running = TopCPU.stillRunning(entry).compactMap { NSRunningApplication(processIdentifier: $0) }
        let app = running.first { $0.activationPolicy == .regular } ?? running.first
        let isWindowedApp = app?.activationPolicy == .regular
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("topcpu.confirm.title", entry.name)
        var body = L("topcpu.confirm.body", String(format: "%.1f%%", entry.percent))
        if !isWindowedApp { body = L("topcpu.confirm.background") + "\n\n" + body }
        alert.informativeText = body
        alert.addButton(withTitle: L("button.cancel"))
        alert.addButton(withTitle: L(isWindowedApp ? "topcpu.open" : "topcpu.openMonitor"))
        alert.addButton(withTitle: L("topcpu.quit"))
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertSecondButtonReturn:
            if isWindowedApp {
                app?.activate(options: [.activateAllWindows])
            } else {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
            }
        case .alertThirdButtonReturn:
            // An app is asked to quit, so it can still offer to save. It may have exited meanwhile.
            if let app {
                if !app.isTerminated { app.terminate() }
            } else {
                TopCPU.terminate(entry)
            }
        default:
            break
        }
    }

    private func showHoverCard(source: HoverSource) {
        let anchor: NSRect
        let preferBelow: Bool
        switch source {
        case .menuBar:
            guard let button = statusItem?.button, let window = button.window else { return }
            let rectInWindow = button.convert(button.bounds, to: nil)
            anchor = window.convertToScreen(rectInWindow)
            preferBelow = true
        case .desktop:
            guard let widget = capybaraWidget, widget.isVisible else { return }
            anchor = widget.frame
            preferBelow = false
        }
        hoverSource = source
        let card = hoverCard ?? CapybaraHoverCard()
        hoverCard = card
        card.show(info: makeHoverInfo(), near: anchor, preferBelow: preferBelow)
    }

    private func makeHoverInfo() -> CapybaraHoverCard.Info {
        let state = controller.status()
        let active = state.sleepPrevented

        let color: NSColor
        if !state.available {
            color = .systemGray
        } else if !active {
            color = .systemIndigo
        } else {
            switch state.alertLevel {
            case .normal: color = .systemGreen
            case .yellow: color = .systemYellow
            case .red: color = .systemRed
            }
        }

        let tempText: String
        if let temp = state.temperatureC {
            tempText = String(format: "%.1f°C · %@", temp, state.reading.thermal.title)
        } else {
            tempText = L("hover.unavailable")
        }

        let cpuText = state.cpuBusy.map { "\(Int($0.rounded()))%" } ?? "—"

        let usageText: String
        if !active {
            usageText = L("hover.sleeping")
        } else if let elapsed = controller.activeDurationSeconds() {
            usageText = durationText(elapsed)
        } else {
            usageText = L("hover.external")
        }

        let powerText: String
        if let battery = state.reading.batteryPercent {
            let src = L(state.reading.onAC ? "menu.monitor.powerAC" : "menu.monitor.powerBattery")
            powerText = "\(Int(battery.rounded()))% · \(src)"
        } else {
            powerText = L(state.reading.onAC ? "menu.monitor.powerAC" : "menu.monitor.powerUnknown")
        }

        var rows: [(label: String, value: String)] = [
            (L("hover.cpuTemp"), tempText),
            (L("hover.cpuLoad"), cpuText),
            (L("hover.activeTime"), usageText),
        ]
        // The countdown to automatic turn-off, only while sleep prevention is on and the timer runs.
        if active, let remaining = controller.autoOffRemainingSeconds() {
            rows.append((L("hover.autoOff"), L("hover.remaining", remainingText(remaining))))
        }
        rows.append((L("hover.power"), powerText))
        rows.append((L("hover.topCPU"), topCPU.isEmpty ? "…" : ""))
        for entry in topCPU {
            let name = entry.name.count > 24 ? entry.name.prefix(23) + "…" : entry.name[...]
            rows.append(("  " + name, String(format: "%.1f%%", entry.percent)))
        }
        return CapybaraHoverCard.Info(title: statusTitle(state: state),
                                      statusColor: color,
                                      rows: rows)
    }

    private func durationText(_ seconds: Int) -> String {
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let secs = seconds % 60
        switch LocalizationTable.currentLanguageName {
        case "zh-Hant":
            if hours > 0 { return "\(hours) 小時 \(minutes) 分" }
            if minutes > 0 { return "\(minutes) 分 \(secs) 秒" }
            return "\(secs) 秒"
        case "ja":
            if hours > 0 { return "\(hours)時間\(minutes)分" }
            if minutes > 0 { return "\(minutes)分\(secs)秒" }
            return "\(secs)秒"
        case "ko":
            if hours > 0 { return "\(hours)시간 \(minutes)분" }
            if minutes > 0 { return "\(minutes)분 \(secs)초" }
            return "\(secs)초"
        default:
            if hours > 0 { return "\(hours)h \(minutes)m" }
            if minutes > 0 { return "\(minutes)m \(secs)s" }
            return "\(secs)s"
        }
    }
}
