import Cocoa

/// Settings are grouped in a sidebar: General, Auto-open, Safety & Notifications,
/// and Advanced. Only the Advanced thresholds are typed; everything else is a
/// checkbox, popup, or button. Help text sits directly under the control it explains.
final class SettingsWindowController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private enum Pane: CaseIterable {
        case general, autoOpen, safety, advanced

        var title: String {
            switch self {
            case .general: return L("settings.tab.general")
            case .autoOpen: return L("settings.tab.autoOpen")
            case .safety: return L("settings.tab.safety")
            case .advanced: return L("settings.tab.advanced")
            }
        }
    }

    let window: NSWindow
    var onSave: ((AppSettings) -> Void)?
    /// Installs the rule, or upgrades an off-only rule. The app delegate asks for the password.
    var onInstallRule: (() -> Void)?
    /// Removes the rule. The app delegate confirms before doing so.
    var onRemoveRule: (() -> Void)?
    /// Refreshed by the app delegate when the window opens.
    var ruleState: PasswordlessRuleState = .none {
        didSet { updateRuleRow() }
    }
    /// Latest sampled values, shown beside the advanced thresholds.
    var currentCPU: Double?
    var currentTemperature: Double?

    private let sidebar = NSTableView()
    private let paneContainer = NSView()
    private var panes: [Pane: NSView] = [:]
    private var fields: [String: NSTextField] = [:]
    /// Custom watch entries are no longer typed here, but they are kept so saving never drops them.
    private var preservedCustomTokens: [String] = []
    private var autoChildren: [NSControl] = []

    private let batteryEnabled = NSButton(checkboxWithTitle: L("settings.battery.inline"), target: nil, action: nil)
    private let batteryField = NSTextField(string: "")
    private let unpluggedEnabled = NSButton(checkboxWithTitle: L("settings.unplug"), target: nil, action: nil)
    private let timerPopup = NSPopUpButton()

    private let autoEnabled = NSButton(checkboxWithTitle: L("settings.auto.enable"), target: nil, action: nil)
    private let cliChecked = NSButton(checkboxWithTitle: L("settings.auto.cli"), target: nil, action: nil)
    private let cursorChecked = NSButton(checkboxWithTitle: L("settings.auto.cursor"), target: nil, action: nil)
    private let antigravityChecked = NSButton(checkboxWithTitle: L("settings.auto.antigravity"), target: nil, action: nil)
    private let windsurfChecked = NSButton(checkboxWithTitle: L("settings.auto.windsurf"), target: nil, action: nil)
    private let vscodeChecked = NSButton(checkboxWithTitle: L("settings.auto.vscode"), target: nil, action: nil)
    private let gracePopup = NSPopUpButton()

    private let notifyEnabled = NSButton(checkboxWithTitle: L("settings.notify"), target: nil, action: nil)
    private let ruleStatusLabel = NSTextField(labelWithString: "")
    private let ruleButton = NSButton(title: "", target: nil, action: nil)

    private let autoResumeEnabled = NSButton(checkboxWithTitle: L("settings.autoResume"), target: nil, action: nil)
    private let autoResumeHelp = NSTextField(wrappingLabelWithString: "")
    private let lockScreenButton = NSButton(title: L("settings.lockScreen.open"), target: nil, action: nil)
    private let lastStopLabel = NSTextField(wrappingLabelWithString: "")
    private let cpuCurrentLabel = NSTextField(labelWithString: "")
    private let temperatureCurrentLabel = NSTextField(labelWithString: "")

    override init() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 470),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = L("settings.title")
        window.isReleasedWhenClosed = false
        super.init()

        configureControls()
        panes = [
            .general: makeGeneralPane(),
            .autoOpen: makeAutoOpenPane(),
            .safety: makeSafetyPane(),
            .advanced: makeAdvancedPane(),
        ]
        window.contentView = makeLayout()
        window.center()
    }

    // MARK: - Layout

    private func makeLayout() -> NSView {
        sidebar.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("pane")))
        sidebar.headerView = nil
        sidebar.style = .sourceList
        sidebar.rowHeight = 26
        sidebar.allowsEmptySelection = false
        sidebar.dataSource = self
        sidebar.delegate = self
        let sidebarScroll = NSScrollView()
        sidebarScroll.documentView = sidebar
        sidebarScroll.hasVerticalScroller = false
        sidebarScroll.drawsBackground = false

        let verticalDivider = NSBox()
        verticalDivider.boxType = .separator
        let horizontalDivider = NSBox()
        horizontalDivider.boxType = .separator

        let reset = NSButton(title: L("button.reset"), target: self, action: #selector(resetDefaults))
        let cancel = NSButton(title: L("button.cancel"), target: self, action: #selector(cancel))
        cancel.keyEquivalent = "\u{1b}"
        let save = NSButton(title: L("button.save"), target: self, action: #selector(saveSettings))
        save.keyEquivalent = "\r"
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let buttons = NSStackView(views: [reset, spacer, cancel, save])
        buttons.orientation = .horizontal
        buttons.spacing = 8

        let container = NSView()
        for view in [sidebarScroll, verticalDivider, paneContainer, horizontalDivider, buttons] {
            view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(view)
        }
        NSLayoutConstraint.activate([
            sidebarScroll.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            sidebarScroll.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
            sidebarScroll.bottomAnchor.constraint(equalTo: horizontalDivider.topAnchor, constant: -12),
            sidebarScroll.widthAnchor.constraint(equalToConstant: 170),

            verticalDivider.leadingAnchor.constraint(equalTo: sidebarScroll.trailingAnchor),
            verticalDivider.topAnchor.constraint(equalTo: container.topAnchor),
            verticalDivider.bottomAnchor.constraint(equalTo: horizontalDivider.topAnchor),
            verticalDivider.widthAnchor.constraint(equalToConstant: 1),

            paneContainer.leadingAnchor.constraint(equalTo: verticalDivider.trailingAnchor),
            paneContainer.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            paneContainer.topAnchor.constraint(equalTo: container.topAnchor),
            paneContainer.bottomAnchor.constraint(equalTo: horizontalDivider.topAnchor),

            horizontalDivider.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            horizontalDivider.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            horizontalDivider.bottomAnchor.constraint(equalTo: buttons.topAnchor, constant: -14),
            horizontalDivider.heightAnchor.constraint(equalToConstant: 1),

            buttons.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
            buttons.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -20),
            buttons.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -16),
        ])
        sidebar.reloadData()
        sidebar.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        return container
    }

    private func showPane(_ pane: Pane) {
        paneContainer.subviews.forEach { $0.removeFromSuperview() }
        guard let view = panes[pane] else { return }
        view.translatesAutoresizingMaskIntoConstraints = false
        paneContainer.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: paneContainer.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: paneContainer.trailingAnchor),
            view.topAnchor.constraint(equalTo: paneContainer.topAnchor),
        ])
    }

    // MARK: - Sidebar

    func numberOfRows(in tableView: NSTableView) -> Int { Pane.allCases.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let label = NSTextField(labelWithString: Pane.allCases[row].title)
        label.lineBreakMode = .byTruncatingTail
        return label
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = sidebar.selectedRow
        guard Pane.allCases.indices.contains(row) else { return }
        showPane(Pane.allCases[row])
    }

    // MARK: - Panes

    private func configureControls() {
        for seconds in [60, 120, 300, 600] {
            gracePopup.addItem(withTitle: L("settings.auto.grace.\(seconds)"))
            gracePopup.lastItem?.tag = seconds
        }
        timerPopup.addItems(withTitles: AutoOffOption.allCases.map { L("timer.\($0.rawValue)") })
        for (index, option) in AutoOffOption.allCases.enumerated() {
            timerPopup.item(at: index)?.tag = option.rawValue
        }
        lockScreenButton.bezelStyle = .rounded
        lockScreenButton.target = self
        lockScreenButton.action = #selector(openLockScreenSettings)
        autoResumeHelp.font = NSFont.systemFont(ofSize: 11)
        autoResumeHelp.textColor = .secondaryLabelColor
        autoResumeHelp.preferredMaxLayoutWidth = 440
        batteryField.alignment = .right
        batteryField.widthAnchor.constraint(equalToConstant: 50).isActive = true
        batteryEnabled.target = self
        batteryEnabled.action = #selector(enablementChanged)
        autoEnabled.target = self
        autoEnabled.action = #selector(enablementChanged)
        cliChecked.toolTip = "claude, codex, gemini, aider, cursor-agent, ollama"
        ruleButton.bezelStyle = .rounded
        ruleButton.target = self
        ruleButton.action = #selector(ruleButtonPressed)
        autoChildren = [cliChecked, cursorChecked, antigravityChecked, windsurfChecked, vscodeChecked, gracePopup]
    }

    private func makeGeneralPane() -> NSView {
        pane([
            row([label(L("settings.autoTimer")), timerPopup]),
            row([batteryEnabled, batteryField, label("%")]),
            unpluggedEnabled,
            divider(),
            caption(L("settings.lockScreen.help")),
            lockScreenButton,
            divider(),
            autoResumeEnabled,
            autoResumeHelp,
            divider(),
            lastStopLabel,
        ])
    }

    private func makeAutoOpenPane() -> NSView {
        let grace = row([label(L("settings.auto.grace.prefix")), gracePopup, label(L("settings.auto.grace.suffix"))])
        let children = indent(pane([cliChecked, cursorChecked, antigravityChecked, windsurfChecked, vscodeChecked, grace],
                                   inset: 0))
        return pane([
            autoEnabled,
            caption(L("settings.auto.help")),
            children,
        ])
    }

    private func makeSafetyPane() -> NSView {
        pane([
            notifyEnabled,
            caption(L("settings.notify.help")),
            divider(),
            row([label(L("settings.rule.label")), ruleStatusLabel, ruleButton]),
            caption(L("settings.rule.help")),
        ])
    }

    private func makeAdvancedPane() -> NSView {
        let samples = numberField("consecutiveSamples")
        let grid = NSGridView(views: [
            [label(L("settings.cpuYellow")), numberField("yellowCPU"), cpuCurrentLabel],
            [label(L("settings.cpuRed")), numberField("redCPU"), NSView()],
            [label(L("settings.tempYellow")), numberField("yellowTemperature"), temperatureCurrentLabel],
            [label(L("settings.tempRed")), numberField("redTemperature"), NSView()],
            [label(L("settings.samples")), samples, NSView()],
        ])
        grid.rowSpacing = 10
        grid.columnSpacing = 12
        let defaults = AppSettings()
        return pane([
            caption(L("settings.advanced.help")),
            grid,
            caption(L("settings.advanced.defaults", defaults.yellowCPU, defaults.redCPU,
                      defaults.yellowTemperature, defaults.redTemperature)),
            caption(L("settings.samples.help", String(intervalSeconds()), String(intervalSeconds()))),
        ])
    }

    // MARK: - View helpers

    private func intervalSeconds() -> Int {
        max(1, Settings.current.sampleIntervalSeconds)
    }

    private func pane(_ views: [NSView], inset: CGFloat = 20) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: inset, left: inset, bottom: inset, right: inset)
        return stack
    }

    private func row(_ views: [NSView]) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.alignment = .firstBaseline
        stack.spacing = 8
        return stack
    }

    private func indent(_ view: NSView) -> NSStackView {
        let stack = NSStackView(views: [view])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 22, bottom: 0, right: 0)
        return stack
    }

    private func label(_ text: String) -> NSTextField {
        NSTextField(labelWithString: text)
    }

    private func caption(_ text: String) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = NSFont.systemFont(ofSize: 11)
        field.textColor = .secondaryLabelColor
        field.preferredMaxLayoutWidth = 440
        return field
    }

    private func divider() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        box.widthAnchor.constraint(equalToConstant: 440).isActive = true
        return box
    }

    private func numberField(_ key: String) -> NSTextField {
        let field = NSTextField(string: "")
        field.alignment = .right
        field.widthAnchor.constraint(equalToConstant: 60).isActive = true
        fields[key] = field
        return field
    }

    // MARK: - State

    func show() {
        loadFields(AppSettings.load())
        updateReadings()
        updateLastStop()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func loadFields(_ settings: AppSettings) {
        fields["yellowCPU"]?.stringValue = String(settings.yellowCPU)
        fields["redCPU"]?.stringValue = String(settings.redCPU)
        fields["yellowTemperature"]?.stringValue = String(settings.yellowTemperature)
        fields["redTemperature"]?.stringValue = String(settings.redTemperature)
        fields["consecutiveSamples"]?.stringValue = String(settings.consecutiveSamples)
        batteryField.stringValue = String(settings.batteryCutoffPercent)
        batteryEnabled.state = settings.batteryCutoffEnabled ? .on : .off
        unpluggedEnabled.state = settings.turnOffWhenUnplugged ? .on : .off
        timerPopup.selectItem(withTag: settings.autoOffMinutes)

        autoEnabled.state = settings.autoTriggerEnabled ? .on : .off
        let watched = Set(settings.autoTriggerItems)
        func checkbox(_ group: [TriggerItem]) -> NSControl.StateValue {
            group.allSatisfy { watched.contains($0.token) } ? .on : .off
        }
        cliChecked.state = checkbox(TriggerPresets.aiCLI)
        cursorChecked.state = checkbox(TriggerPresets.cursor)
        antigravityChecked.state = checkbox(TriggerPresets.antigravity)
        windsurfChecked.state = checkbox(TriggerPresets.windsurf)
        vscodeChecked.state = checkbox(TriggerPresets.vscode)
        let presetTokens = Set(TriggerPresets.all.map(\.token))
        preservedCustomTokens = settings.autoTriggerItems.filter { !presetTokens.contains($0) }
        if !gracePopup.selectItem(withTag: settings.autoTriggerGraceSeconds) {
            gracePopup.selectItem(withTag: 120)
        }

        autoResumeEnabled.state = settings.autoResumeAfterCooldown ? .on : .off
        notifyEnabled.state = settings.notificationsEnabled ? .on : .off
        updateRuleRow()
        updateEnablement()
    }

    private func updateLastStop() {
        guard let stop = Settings.lastStop() else {
            lastStopLabel.stringValue = L("settings.lastStop.none")
            return
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "MM/dd HH:mm"
        lastStopLabel.stringValue = L("settings.lastStop", formatter.string(from: stop.date), L(stop.reason))
        lastStopLabel.font = NSFont.systemFont(ofSize: 11)
        lastStopLabel.textColor = .secondaryLabelColor
    }

    private func updateReadings() {
        let unavailable = L("settings.advanced.unavailable")
        cpuCurrentLabel.stringValue = L("settings.advanced.current",
                                        currentCPU.map { String(format: "%.0f%%", $0) } ?? unavailable)
        temperatureCurrentLabel.stringValue = L("settings.advanced.current",
                                                currentTemperature.map { String(format: "%.0f°C", $0) } ?? unavailable)
    }

    /// Battery % is only editable while its checkbox is on; the watch list and
    /// grace period are only editable while auto-open is on.
    private func updateEnablement() {
        batteryField.isEnabled = batteryEnabled.state == .on
        let autoOn = autoEnabled.state == .on
        autoChildren.forEach { $0.isEnabled = autoOn }
    }

    private func updateRuleRow() {
        ruleStatusLabel.stringValue = L(ruleState.labelKey)
        switch ruleState {
        case .none: ruleButton.title = L("settings.rule.install")
        case .offOnly: ruleButton.title = L("settings.rule.upgrade")
        case .onAndOff: ruleButton.title = L("settings.rule.remove")
        }
        // Auto-resume needs the complete rule; without it the checkbox is disabled.
        let ready = ruleState == .onAndOff
        autoResumeEnabled.isEnabled = ready
        autoResumeHelp.stringValue = ready ? L("settings.autoResume.help") : L("settings.autoResume.needsRule")
    }

    @objc private func enablementChanged() {
        updateEnablement()
    }

    @objc private func ruleButtonPressed() {
        if ruleState == .onAndOff {
            onRemoveRule?()
        } else {
            onInstallRule?()
        }
    }

    @objc private func saveSettings() {
        func integer(_ key: String) -> Int? {
            Int(fields[key]?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
        }
        guard let yellowCPU = integer("yellowCPU"),
              let redCPU = integer("redCPU"),
              let yellowTemperature = integer("yellowTemperature"),
              let redTemperature = integer("redTemperature"),
              let consecutiveSamples = integer("consecutiveSamples"),
              let batteryCutoffPercent = Int(batteryField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            showValidationError(L("settings.invalid"))
            return
        }
        var settings = AppSettings()
        settings.yellowCPU = yellowCPU
        settings.redCPU = redCPU
        settings.yellowTemperature = yellowTemperature
        settings.redTemperature = redTemperature
        settings.consecutiveSamples = consecutiveSamples
        settings.batteryCutoffPercent = batteryCutoffPercent
        settings.batteryCutoffEnabled = batteryEnabled.state == .on
        settings.turnOffWhenUnplugged = unpluggedEnabled.state == .on
        settings.autoOffMinutes = timerPopup.selectedTag()
        settings.autoTriggerEnabled = autoEnabled.state == .on
        settings.autoTriggerGraceSeconds = gracePopup.selectedTag()
        settings.notificationsEnabled = notifyEnabled.state == .on
        settings.autoResumeAfterCooldown = autoResumeEnabled.state == .on

        // Presets first, then the custom entries kept from before; duplicates are dropped.
        var watched: [String] = []
        if cliChecked.state == .on { watched += TriggerPresets.aiCLI.map(\.token) }
        if cursorChecked.state == .on { watched += TriggerPresets.cursor.map(\.token) }
        if antigravityChecked.state == .on { watched += TriggerPresets.antigravity.map(\.token) }
        if windsurfChecked.state == .on { watched += TriggerPresets.windsurf.map(\.token) }
        if vscodeChecked.state == .on { watched += TriggerPresets.vscode.map(\.token) }
        watched += preservedCustomTokens
        var seen = Set<String>()
        settings.autoTriggerItems = watched.filter { seen.insert($0).inserted }
        if settings.autoTriggerEnabled && settings.autoTriggerItems.isEmpty {
            showValidationError(L("settings.auto.empty"))
            return
        }

        if let validationError = settings.validationError {
            showValidationError(validationError)
            return
        }
        settings.save()
        onSave?(settings)
        window.orderOut(nil)
    }

    private func showValidationError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: L("button.ok"))
        alert.runModal()
    }

    @objc private func resetDefaults() {
        loadFields(AppSettings())
        preservedCustomTokens = []
    }

    /// Opens System Settings at Lock Screen. Only the pane is opened; nothing is changed.
    @objc private func openLockScreenSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Lock-Screen-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func cancel() {
        window.orderOut(nil)
    }
}
