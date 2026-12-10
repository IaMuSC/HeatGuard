import Cocoa
import ServiceManagement
import Darwin

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let backend = OwnershipRealPowerBackend()
    private let stateStore = FileOwnershipStore()
    private lazy var ownership = PowerOwnershipManager(backend: backend, store: stateStore)
    private let worker = DispatchQueue(label: "com.heatguard.worker", qos: .utility)
    private let sampler = HardwareSampler()
    private let menu = NSMenu()
    private var statusItem: NSStatusItem!
    private var settingsWindow: SettingsWindowController?
    private var aboutWindow: AboutWindowController?
    private var pollTimer: Timer?
    private var signalSources: [DispatchSourceSignal] = []
    private var powerOffObserver: NSObjectProtocol?
    private var pollInFlight = false
    private var terminationAttempted = false
    private var didAskAboutStaleMarker = false
    private var automaticOffInFlight = false
    private var sleepDisabled: Bool?
    private var ownershipAssessment: OwnershipAssessment = .unknown
    private var lastSample: SafetySample?
    private var counters = SampleCounters()
    private var warningReason: SafetyReason?
    private var timerDeadline: Date? {
        get { UserDefaults.standard.object(forKey: "timerDeadline") as? Date }
        set {
            if let newValue { UserDefaults.standard.set(newValue, forKey: "timerDeadline") }
            else { UserDefaults.standard.removeObject(forKey: "timerDeadline") }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menu.delegate = self
        statusItem.menu = menu
        installTerminationSignalHandlers()
        installPowerOffObserver()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.poll() }
        poll()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        terminationAttempted = true
        worker.async { [weak self] in
            guard let self else { return }
            let result = self.ownership.restore(for: .quit, allowAdministratorPrompt: true)
            DispatchQueue.main.async {
                self.reportRestoreResult(result)
                NSApp.reply(toApplicationShouldTerminate: true)
            }
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        pollTimer?.invalidate()
        if let powerOffObserver { NSWorkspace.shared.notificationCenter.removeObserver(powerOffObserver) }
        guard !terminationAttempted else { return }
        // Last-resort asynchronous restore for paths that bypass applicationShouldTerminate.
        worker.async { [weak self] in
            guard let self else { return }
            let result = self.ownership.restore(for: .quit, allowAdministratorPrompt: true)
            if case .failed(let message) = result {
                DispatchQueue.main.async { self.deliverLoudWarning(LF("alert.restoreFailed", message as NSString)) }
            }
        }
    }

    func menuWillOpen(_ menu: NSMenu) { rebuildMenu() }

    private func poll() {
        guard !pollInFlight else { return }
        pollInFlight = true
        worker.async { [weak self] in
            guard let self else { return }
            let state = self.backend.readSleepDisabled()
            let assessment = self.ownership.assessment(processIsAlive: PowerOwnershipManager.processIsAlive)
            let sample = state == true ? self.sampler.sample() : nil
            let ruleStatus = self.backend.passwordlessOffRuleInstalled(for: NSUserName())
            DispatchQueue.main.async {
                self.pollInFlight = false
                self.sleepDisabled = state
                self.ownershipAssessment = assessment
                self.lastSample = sample
                self.ruleStatus = ruleStatus
                if state != true {
                    self.counters = SampleCounters()
                    self.warningReason = nil
                    if state == false { self.timerDeadline = nil }
                } else if let sample {
                    self.evaluate(sample)
                }
                self.refreshIcon()
                if case .stale = assessment, !self.didAskAboutStaleMarker {
                    self.didAskAboutStaleMarker = true
                    self.askAboutStaleMarker()
                }
                self.rebuildMenu()
            }
        }
    }

    private var ruleStatus: Bool?

    private func evaluate(_ sample: SafetySample) {
        let settings = AppSettings.load()
        let decision = SafetyEvaluator.evaluate(sample: sample, settings: settings, previous: counters,
                                                timerDeadline: timerDeadline, now: Date())
        counters = decision.counters
        warningReason = decision.warning
        if let cutoff = decision.cutoff { attemptAutomaticOff(reason: cutoff) }
    }

    private func attemptAutomaticOff(reason: SafetyReason) {
        guard !automaticOffInFlight else { return }
        automaticOffInFlight = true
        warningReason = reason
        refreshIcon()
        worker.async { [weak self] in
            guard let self else { return }
            let result = self.ownership.restoreIfOwned(allowAdministratorPrompt: false)
            DispatchQueue.main.async {
                self.automaticOffInFlight = false
                switch result {
                case .completed:
                    self.timerDeadline = nil
                    self.warningReason = nil
                    self.deliverNotification(title: L("app.name"), body: self.cutoffMessage(reason))
                    self.poll()
                case .notOwned:
                    self.warningReason = reason
                    self.deliverLoudWarning(L("alert.notOwned"))
                case .failure(let message):
                    self.warningReason = reason
                    self.deliverLoudWarning(LF("alert.autoOffFailed", message as NSString))
                    self.scheduleAutomaticRetry(reason: reason)
                case .cancelled:
                    self.deliverLoudWarning(L("alert.operationCancelled"))
                    self.scheduleAutomaticRetry(reason: reason)
                case .alreadyEnabled, .failed:
                    self.scheduleAutomaticRetry(reason: reason)
                }
                self.refreshIcon()
                self.rebuildMenu()
            }
        }
    }

    private func scheduleAutomaticRetry(reason: SafetyReason) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
            guard let self, self.sleepDisabled == true else { return }
            self.attemptAutomaticOff(reason: reason)
        }
    }

    private func cutoffMessage(_ reason: SafetyReason) -> String {
        switch reason {
        case .cpu: return AppLanguage.traditionalChinese ? "CPU 持續超過安全門檻，已恢復正常睡眠。" : "CPU remained above the safety limit. Normal sleep has been restored."
        case .temperature: return AppLanguage.traditionalChinese ? "溫度持續超過安全門檻，已恢復正常睡眠。" : "Temperature remained above the safety limit. Normal sleep has been restored."
        case .thermal: return AppLanguage.traditionalChinese ? "系統熱狀態嚴重，已恢復正常睡眠。" : "System thermal state is serious. Normal sleep has been restored."
        case .battery: return AppLanguage.traditionalChinese ? "電池電量已達設定門檻，已恢復正常睡眠。" : "Battery reached the configured cutoff. Normal sleep has been restored."
        case .unplugged: return AppLanguage.traditionalChinese ? "已拔除電源，已恢復正常睡眠。" : "Power was unplugged. Normal sleep has been restored."
        case .timer: return AppLanguage.traditionalChinese ? "自動關閉時間已到，已恢復正常睡眠。" : "The auto-off timer expired. Normal sleep has been restored."
        }
    }

    private func performManualToggle() {
        let wasOn = sleepDisabled == true
        worker.async { [weak self] in
            guard let self else { return }
            let result = wasOn ? self.ownership.manualDisable() : self.ownership.enable()
            let updatedState = self.backend.readSleepDisabled()
            let updatedAssessment = self.ownership.assessment(processIsAlive: PowerOwnershipManager.processIsAlive)
            DispatchQueue.main.async {
                switch result {
                case .completed:
                    if updatedState == true && !wasOn { self.activateTimer(minutes: AppSettings.load().autoOffMinutes) }
                    if updatedState != true { self.timerDeadline = nil }
                case .alreadyEnabled: break
                case .notOwned: break
                case .cancelled: break
                case .failed(let message): self.showAlert(LF("alert.operationFailed", message as NSString), style: .warning)
                }
                self.sleepDisabled = updatedState
                self.ownershipAssessment = updatedAssessment
                self.counters = SampleCounters()
                self.warningReason = nil
                self.refreshIcon()
                self.rebuildMenu()
            }
        }
    }

    private func activateTimer(minutes: Int) {
        guard let option = AutoOffOption(rawValue: minutes), option != .off else {
            timerDeadline = nil
            return
        }
        timerDeadline = Date().addingTimeInterval(TimeInterval(minutes * 60))
    }

    @objc private func selectAutoOff(_ sender: NSMenuItem) {
        let minutes = sender.tag
        var settings = AppSettings.load()
        settings.autoOffMinutes = minutes
        settings.save()
        if sleepDisabled == true { activateTimer(minutes: minutes) }
        else { timerDeadline = nil }
        rebuildMenu()
    }

    @objc private func openSettings() {
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController()
            settingsWindow?.onSave = { [weak self] settings in
                guard let self else { return }
                if self.sleepDisabled == true, self.timerDeadline != nil {
                    self.activateTimer(minutes: settings.autoOffMinutes)
                }
                self.poll()
            }
        }
        settingsWindow?.show()
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            showAlert(LF("alert.operationFailed", error.localizedDescription as NSString), style: .warning)
        }
        rebuildMenu()
    }

    @objc private func showAbout() {
        if aboutWindow == nil { aboutWindow = AboutWindowController() }
        aboutWindow?.show()
    }

    @objc private func installPasswordlessRule() {
        let alert = NSAlert()
        alert.messageText = L("confirm.install.title")
        alert.informativeText = L("confirm.install.body")
        alert.alertStyle = .warning
        alert.addButton(withTitle: L("installRule"))
        alert.addButton(withTitle: L("cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        worker.async { [weak self] in
            guard let self else { return }
            let result = self.backend.installPasswordlessOffRule(for: NSUserName())
            let installed = self.backend.passwordlessOffRuleInstalled(for: NSUserName())
            DispatchQueue.main.async {
                self.ruleStatus = installed
                switch result {
                case .success: self.deliverNotification(title: L("app.name"), body: L("rule.installed"))
                case .cancelled: self.showAlert(L("alert.operationCancelled"), style: .informational)
                case .failure(let message): self.showAlert(LF("alert.installFailed", message as NSString), style: .warning)
                }
                self.rebuildMenu()
            }
        }
    }

    private func askAboutStaleMarker() {
        let alert = NSAlert()
        alert.messageText = L("confirm.stale.title")
        alert.informativeText = L("confirm.stale.body")
        alert.alertStyle = .warning
        alert.addButton(withTitle: L("stale.turnOff"))
        alert.addButton(withTitle: L("stale.adopt"))
        let turnOff = alert.runModal() == .alertFirstButtonReturn
        worker.async { [weak self] in
            guard let self else { return }
            let result = self.ownership.resolveStaleMarker(turnOff: turnOff)
            let state = self.backend.readSleepDisabled()
            let assessment = self.ownership.assessment(processIsAlive: PowerOwnershipManager.processIsAlive)
            DispatchQueue.main.async {
                self.sleepDisabled = state
                self.ownershipAssessment = assessment
                if case .failed(let message) = result { self.showAlert(LF("alert.staleFailed", message as NSString), style: .warning) }
                self.poll()
            }
        }
    }

    private func installTerminationSignalHandlers() {
        for number in [SIGINT, SIGTERM, SIGHUP] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: DispatchQueue.global(qos: .utility))
            source.setEventHandler { [weak self] in self?.handleTerminationSignal() }
            source.resume()
            signalSources.append(source)
        }
    }

    private func handleTerminationSignal() {
        guard !terminationAttempted else { return }
        terminationAttempted = true
        worker.async { [weak self] in
            guard let self else { return }
            let result = self.ownership.restore(for: .signal, allowAdministratorPrompt: true)
            DispatchQueue.main.async {
                self.reportRestoreResult(result)
                NSApp.terminate(nil)
            }
        }
    }

    private func installPowerOffObserver() {
        powerOffObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willPowerOffNotification,
                                                                             object: nil, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.worker.async {
                let result = self.ownership.restore(for: .logoutOrShutdown, allowAdministratorPrompt: true)
                DispatchQueue.main.async { self.reportRestoreResult(result) }
            }
        }
    }

    private func reportRestoreResult(_ result: OwnershipOperationResult) {
        switch result {
        case .failed(let message): deliverLoudWarning(LF("alert.restoreFailed", message as NSString))
        case .cancelled: deliverLoudWarning(LF("alert.restoreFailed", L("alert.operationCancelled") as NSString))
        default: break
        }
        poll()
    }

    private func showAlert(_ message: String, style: NSAlert.Style) {
        let alert = NSAlert()
        alert.messageText = message
        alert.alertStyle = style
        alert.addButton(withTitle: L("about.close"))
        alert.runModal()
    }

    private func deliverNotification(title: String, body: String) {
        let notification = NSUserNotification()
        notification.title = title
        notification.informativeText = body
        NSUserNotificationCenter.default.deliver(notification)
    }

    private func deliverLoudWarning(_ message: String) {
        deliverNotification(title: L("app.name"), body: message)
        showAlert(message, style: .critical)
    }

    private func refreshIcon() {
        guard let button = statusItem?.button else { return }
        let on = sleepDisabled == true
        let symbol = NSImage(systemSymbolName: on ? "cup.and.saucer.fill" : "cup.and.saucer",
                             accessibilityDescription: L("app.name"))
        symbol?.isTemplate = true
        button.image = symbol
        switch warningReason {
        case .some(.thermal), .some(.temperature), .some(.cpu): button.title = " 🟡"
        case .some(.battery), .some(.unplugged), .some(.timer): button.title = " 🔴"
        case .none: button.title = ""
        }
        button.toolTip = statusTitle()
    }

    private func statusTitle() -> String {
        switch ownershipAssessment {
        case .owned: return L("status.owned")
        case .enabledBySomethingElse, .stale: return L("status.other")
        case .disabled: return L("status.off")
        case .unknown: return L("status.unknown")
        }
    }

    private func rebuildMenu() {
        menu.removeAllItems()
        let status = NSMenuItem(title: statusTitle(), action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)

        if let sample = lastSample, sleepDisabled == true {
            menu.addItem(disabledItem(sample.batteryPercent.map { "\(L("battery")): \($0)% · \(sample.isOnBattery == true ? L("power.battery") : L("power.ac"))" } ?? "\(L("battery")): —"))
            menu.addItem(disabledItem(sample.temperatureC.map { "\(L("temperature")): \(String(format: "%.1f", $0))°C" } ?? L("temperature.unavailable")))
            menu.addItem(disabledItem(sample.cpuPercent.map { "CPU: \($0)%" } ?? L("cpu.unavailable")))
            menu.addItem(disabledItem("\(AppLanguage.traditionalChinese ? "熱狀態" : "Thermal"): \(thermalTitle(sample.thermal))"))
        } else if sleepDisabled == true {
            menu.addItem(disabledItem(L("temperature.unavailable")))
        }
        if let deadline = timerDeadline {
            menu.addItem(disabledItem(LF("timer.remaining", remainingText(until: deadline) as NSString)))
        }
        if let ruleStatus {
            menu.addItem(disabledItem(L(ruleStatus ? "rule.installed" : "rule.missing")))
        } else {
            menu.addItem(disabledItem(L("rule.unknown")))
        }
        menu.addItem(.separator())

        let toggleTitle = sleepDisabled == true
            ? (ownershipAssessment == .owned ? L("toggle.off") : L("toggle.manualOff"))
            : L("toggle.on")
        let toggle = NSMenuItem(title: toggleTitle, action: #selector(performManualToggle), keyEquivalent: "t")
        toggle.target = self
        menu.addItem(toggle)

        let timerItem = NSMenuItem(title: L("timer"), action: nil, keyEquivalent: "")
        let timerMenu = NSMenu()
        for option in AutoOffOption.allCases {
            let item = NSMenuItem(title: L("timer.\(option.rawValue)"), action: #selector(selectAutoOff(_:)), keyEquivalent: "")
            item.target = self
            item.tag = option.rawValue
            if AppSettings.load().autoOffMinutes == option.rawValue { item.state = .on }
            timerMenu.addItem(item)
        }
        timerItem.submenu = timerMenu
        menu.addItem(timerItem)
        menu.addItem(.separator())

        let settings = NSMenuItem(title: L("settings"), action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        let login = NSMenuItem(title: L("login"), action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        let about = NSMenuItem(title: L("about"), action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)
        let install = NSMenuItem(title: L("installRule"), action: #selector(installPasswordlessRule), keyEquivalent: "")
        install.target = self
        menu.addItem(install)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: L("quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)
    }

    private func disabledItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func thermalTitle(_ level: ThermalLevel) -> String {
        switch level {
        case .nominal: return L("thermal.nominal")
        case .fair: return L("thermal.fair")
        case .serious: return L("thermal.serious")
        case .critical: return L("thermal.critical")
        case .unknown: return L("thermal.unknown")
        }
    }

    private func remainingText(until deadline: Date) -> String {
        let seconds = max(0, Int(deadline.timeIntervalSinceNow))
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        if AppLanguage.traditionalChinese {
            return hours > 0 ? "\(hours) 小時 \(minutes) 分" : "\(minutes) 分"
        }
        return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
    }
}
