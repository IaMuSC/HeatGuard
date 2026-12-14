import Cocoa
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
    private var signalSources: [DispatchSourceSignal] = []
    private var powerOffObserver: NSObjectProtocol?
    private var ruleStatus: PasswordlessRuleState?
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
    private var statusHoverTracker: HoverTrackingView?
    private var didAskAboutStaleMarker = false
    private var sampleInFlight = false
    private var terminationInProgress = false
    private var terminationApproved = false
    private var lastPresentedWarning: String?
    private var lastCutoffNotice: CutoffReason?
    private var notificationDelegateInstalled = false
    private var menuIsOpen = false
    /// Set when the menu changed shape while open; applied in menuDidClose.
    private var menuNeedsRebuild = false
    private var triggerMonitor: AutoTriggerMonitor?
    private var triggerState = AutoTriggerState()
    private var lastTriggerMatches: [String] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        Settings.registerDefaults()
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
        // The rule check spawns `stat` and `visudo`. It is only needed to label a
        // menu item, so it runs when the menu is first opened rather than at
        // launch; launch now only spends the one `pmset -g` read that bootstrap
        // requires.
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
        controller.restoreIfOwned(for: .quit, allowPrompt: true) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.reportRestore(result, showDialog: true)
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
        guard !terminationApproved else { return }
        // Last-resort attempt for termination paths that bypass the normal quit request.
        controller.restoreIfOwned(for: .applicationWillTerminate, allowPrompt: true) { [weak self] result in
            DispatchQueue.main.async { self?.reportRestore(result, showDialog: false) }
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        hoverSource = nil
        hoverCard?.hide()
        // Not tracking yet, so a full rebuild is safe here.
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
        guard !sampleInFlight else { return }
        sampleInFlight = true
        controller.sampleNow { [weak self] decision in
            DispatchQueue.main.async {
                guard let self else { return }
                self.sampleInFlight = false
                self.handleSampleResult(decision)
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
        guard let decision else {
            let message = L("error.readState")
            if lastPresentedWarning != message {
                lastPresentedWarning = message
                deliverWarning(message, showDialog: false)
            }
            return
        }

        let state = controller.status()
        // Any path that ends sleep prevention (cutoff, timer, manual) clears the
        // automatic-session flag, so a later trigger cannot act on it.
        if !state.reading.sleepDisabled { triggerState.autoEnabled = false }
        if state.warning == nil { lastPresentedWarning = nil }
        if state.pendingAutoOff, let warning = state.warning {
            if warning != lastPresentedWarning {
                lastPresentedWarning = warning
                deliverWarning(warning, showDialog: true)
            }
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
        controller.toggle { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .succeeded:
                    // A manual change always hands the session back to the user.
                    self.triggerState.autoEnabled = false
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

    @objc private func selectCapybaraDisplay(_ sender: NSMenuItem) {
        guard let mode = CapybaraDisplayMode(rawValue: sender.tag) else { return }
        var settings = Settings.current
        settings.capybaraDisplay = mode
        Settings.save(settings)
        applyDisplayMode()
        refreshMenu()
    }

    @objc private func selectAutoOff(_ sender: NSMenuItem) {
        var settings = Settings.current
        settings.autoOffMinutes = sender.tag
        Settings.save(settings)
        restartTimerOrWarn()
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
            }
        }
        settingsWindow?.ruleState = ruleStatus ?? .none
        settingsWindow?.onInstallRule = { [weak self] in self?.installPasswordlessRule() }
        settingsWindow?.onRemoveRule = { [weak self] in self?.removePasswordlessRule() }
        let status = controller.status()
        settingsWindow?.currentCPU = status.cpuBusy
        settingsWindow?.currentTemperature = status.temperatureC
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

    /// Automatic turn-on is unattended, so it never asks for Touch ID. When the
    /// passwordless rule covers turn-on, `sudo -n` succeeds with no prompt.
    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            deliverWarning(error.localizedDescription, showDialog: true)
        }
        refreshMenu()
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

    @objc private func installPasswordlessRule() {
        guard let rule = SudoersInstaller.rule(username: NSUserName()) else {
            deliverWarning(L("error.ruleValidation"), showDialog: true)
            return
        }
        // 1.1.x installed a rule that only allowed turn-off. Offer the upgrade
        // explicitly instead of silently failing to install a different rule.
        let upgradeNeeded = ruleStatus.map { $0.needsUpgrade } ?? true
        let alert = NSAlert()
        if upgradeNeeded {
            alert.messageText = L("rule.upgrade.title")
            alert.informativeText = L("rule.upgrade.message", SudoersInstaller.path, rule, SudoersInstaller.path)
            alert.addButton(withTitle: L("rule.upgrade.action"))
        } else {
            alert.messageText = L("rule.explain.title")
            alert.informativeText = L("rule.explain.message", SudoersInstaller.path, rule)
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
        guard settings.autoTriggerEnabled else {
            // Turning the feature off stops watching. The current session, if any,
            // stays as it is and is no longer switched off automatically.
            triggerMonitor?.stop()
            triggerMonitor = nil
            triggerState = AutoTriggerState()
            lastTriggerMatches = []
            return
        }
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
        guard settings.autoTriggerEnabled else { return }
        lastTriggerMatches = matches
        let action = AutoTriggerPolicy.evaluate(active: active,
                                                sleepDisabled: controller.reading.sleepDisabled,
                                                now: Date(),
                                                graceSeconds: settings.autoTriggerGraceSeconds,
                                                state: &triggerState)
        switch action {
        case .none: break
        case .enable: beginAutoEnable(matches: matches)
        case .disable: beginAutoDisable(graceSeconds: settings.autoTriggerGraceSeconds)
        }
    }

    /// Enabling keeps the administrator fallback when the passwordless rule is
    /// absent. It runs at most once per trigger run, so a cancel is not asked again.
    private func beginAutoEnable(matches: [String]) {
        let reading = controller.reading
        if let blocker = AutoTriggerPolicy.enableBlocker(thermal: reading.thermal,
                                                         batteryPercent: reading.batteryPercent,
                                                         onAC: reading.onAC,
                                                         settings: Settings.current) {
            notifyEvent(L("auto.skipped"), body: blocker.localizedDescription)
            return
        }
        // Unattended: never a Touch ID prompt. Without a rule that covers
        // turn-on this fails and is reported instead of prompting in the background.
        controller.enableSleep { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .succeeded:
                    self.triggerState.autoEnabled = self.controller.ownsSleepDisabled
                    self.notifyEvent(L("auto.on"), body: L("auto.on.body", matches.joined(separator: ", ")))
                    self.sampleNow()
                case .cancelled:
                    self.deliverWarning(L("auto.cancelled"), showDialog: false)
                case .failed(let message):
                    self.deliverWarning(message, showDialog: false)
                }
                self.refreshMenu()
            }
        }
    }

    /// Automatic turn-off never prompts (`allowPrompt: false`), like the safety
    /// cutoffs; without the passwordless rule the failure is reported instead.
    private func beginAutoDisable(graceSeconds: Int) {
        guard triggerState.autoEnabled, controller.ownsSleepDisabled else {
            triggerState.autoEnabled = false
            return
        }
        controller.disableSleep(manual: false, reason: L("stop.autoTrigger")) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .succeeded:
                    self.triggerState.autoEnabled = false
                    let minutes = max(1, graceSeconds / 60)
                    self.notifyEvent(L("auto.off"), body: L("auto.off.body", String(minutes)))
                    self.sampleNow()
                case .cancelled:
                    self.deliverWarning(L("error.cancelled"), showDialog: false)
                case .failed(let message):
                    if message != self.lastPresentedWarning {
                        self.lastPresentedWarning = message
                        self.deliverWarning(message, showDialog: false)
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

    private func installTerminationSignalHandlers() {
        for number in [SIGINT, SIGTERM, SIGHUP] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .global(qos: .utility))
            source.setEventHandler { [weak self] in self?.restoreAfterSignal() }
            source.resume()
            signalSources.append(source)
        }
    }

    private func restoreAfterSignal() {
        controller.restoreIfOwned(for: .signal, allowPrompt: true) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.reportRestore(result, showDialog: true)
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
            self?.controller.restoreIfOwned(for: .logoutOrShutdown, allowPrompt: true) { [weak self] result in
                DispatchQueue.main.async { self?.reportRestore(result, showDialog: true) }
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
        UNUserNotificationCenter.current().delegate = self
    }

    private func deliverNotice(_ title: String, body: String) {
        installNotificationDelegateIfNeeded()
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            let enqueue = {
                let content = UNMutableNotificationContent()
                content.title = title
                content.body = body
                content.sound = .default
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
        applyCapybara(sleeping: !state.reading.sleepDisabled, sweatDrops: drops,
                      interval: CapybaraModel.frameInterval(sleepDisabled: state.reading.sleepDisabled,
                                                            cpuBusy: state.cpuBusy))
        if let button = statusItem?.button {
            button.title = appearance.badge
        }
        if hoverCard?.isVisible == true {
            hoverCard?.update(info: makeHoverInfo())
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
                                                  sleeping: !state.reading.sleepDisabled,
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
        applyCapybara(sleeping: !state.reading.sleepDisabled, sweatDrops: drops, interval: interval)
    }

    private func refreshMenu() {
        updateStatusItem()
        rebuildMenu()
    }

    private func rebuildMenu() {
        guard statusItem != nil else { return }
        let state = controller.status()
        let owned = controller.ownsSleepDisabled

        var items: [NSMenuItem] = []
        items.append(disabledItem(statusTitle(state: state, owned: owned)))
        if state.reading.sleepDisabled {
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
            if let seconds = controller.autoOffRemainingSeconds() {
                items.append(disabledItem(L("menu.autoTimer.remaining", remainingText(seconds))))
            } else if !owned {
                items.append(disabledItem(L("menu.autoTimer.otherOwner")))
            }
        }

        if let warning = state.warning {
            items.append(disabledItem(warning))
        }
        if let ruleStatus {
            let ruleKey: String
            switch ruleStatus {
            case .none: ruleKey = "notice.ruleMissing"
            case .offOnly: ruleKey = "notice.ruleOffOnly"
            case .onAndOff: ruleKey = "notice.ruleInstalled"
            }
            items.append(disabledItem(L(ruleKey)))
        }
        if Settings.current.autoTriggerEnabled {
            let line = lastTriggerMatches.isEmpty
                ? L("auto.menu.idle")
                : L("auto.menu.active", lastTriggerMatches.joined(separator: ", "))
            items.append(disabledItem(line))
        }
        items.append(.separator())
        let toggle = NSMenuItem(title: L(state.reading.sleepDisabled ? "menu.toggle.disable" : "menu.toggle.enable"),
                                action: #selector(toggleSleep), keyEquivalent: "t")
        toggle.target = self
        items.append(toggle)

        let timerItem = NSMenuItem(title: L("menu.autoTimer"), action: nil, keyEquivalent: "")
        let timerMenu = NSMenu()
        for option in AutoOffOption.allCases {
            let item = NSMenuItem(title: option.title, action: #selector(selectAutoOff(_:)), keyEquivalent: "")
            item.target = self
            item.tag = option.rawValue
            if Settings.current.autoOffMinutes == option.rawValue { item.state = .on }
            timerMenu.addItem(item)
        }
        timerItem.submenu = timerMenu
        items.append(timerItem)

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
        let login = NSMenuItem(title: L("menu.settings.launch"), action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        items.append(login)
        let rule = NSMenuItem(title: L(ruleMenuKey()), action: #selector(installPasswordlessRule), keyEquivalent: "")
        rule.target = self
        items.append(rule)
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
        items.append(.separator())
        let quit = NSMenuItem(title: L("menu.quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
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

    private func ruleMenuKey() -> String {
        switch ruleStatus ?? .none {
        case .offOnly: return "menu.settings.rule.upgrade"
        case .onAndOff: return "menu.settings.rule.installed"
        case .none: return "menu.settings.rule"
        }
    }

    private func statusTitle(state: PowerStatus, owned: Bool) -> String {
        guard state.available else { return L("menu.status.unavailable") }
        if !state.reading.sleepDisabled { return L("menu.status.disabled") }
        return owned ? L("menu.status.enabledOwned") : L("menu.status.enabled")
    }

    private func disabledItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func remainingText(_ seconds: Int) -> String {
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        if AppLanguage.traditionalChinese {
            return hours > 0 ? "\(hours) 小時 \(minutes) 分" : "\(minutes) 分"
        }
        return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
    }

    private func handleHover(source: HoverSource, hovering: Bool) {
        if hovering {
            guard !menuIsOpen else { return }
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
        } else if hoverSource == source {
            hoverSource = nil
            hoverCard?.hide()
        }
    }

    private func makeHoverInfo() -> CapybaraHoverCard.Info {
        let state = controller.status()
        let owned = controller.ownsSleepDisabled
        let zh = AppLanguage.traditionalChinese
        let active = state.reading.sleepDisabled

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
            tempText = zh ? "無法讀取" : "Unavailable"
        }

        let cpuText = state.cpuBusy.map { "\(Int($0.rounded()))%" } ?? "—"

        let usageText: String
        if !active {
            usageText = zh ? "休眠中" : "Sleeping"
        } else if let elapsed = controller.activeDurationSeconds() {
            let elapsedStr = durationText(elapsed)
            if let remaining = controller.autoOffRemainingSeconds() {
                usageText = zh
                    ? "\(elapsedStr)（剩 \(remainingText(remaining))）"
                    : "\(elapsedStr) (\(remainingText(remaining)) left)"
            } else {
                usageText = elapsedStr
            }
        } else {
            usageText = zh ? "外部開啟" : "External"
        }

        let powerText: String
        if let battery = state.reading.batteryPercent {
            let src = L(state.reading.onAC ? "menu.monitor.powerAC" : "menu.monitor.powerBattery")
            powerText = "\(Int(battery.rounded()))% · \(src)"
        } else {
            powerText = L(state.reading.onAC ? "menu.monitor.powerAC" : "menu.monitor.powerUnknown")
        }

        let rows: [(label: String, value: String)] = [
            (zh ? "CPU 溫度" : "CPU Temp", tempText),
            (zh ? "CPU 使用率" : "CPU Load", cpuText),
            (zh ? "使用時間" : "Active Time", usageText),
            (zh ? "電源狀態" : "Power", powerText),
        ]
        return CapybaraHoverCard.Info(title: statusTitle(state: state, owned: owned),
                                      statusColor: color,
                                      rows: rows)
    }

    private func durationText(_ seconds: Int) -> String {
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let secs = seconds % 60
        if AppLanguage.traditionalChinese {
            if hours > 0 { return "\(hours) 小時 \(minutes) 分" }
            if minutes > 0 { return "\(minutes) 分 \(secs) 秒" }
            return "\(secs) 秒"
        }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        if minutes > 0 { return "\(minutes)m \(secs)s" }
        return "\(secs)s"
    }
}
