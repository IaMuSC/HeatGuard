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
    /// Runs the manual update check from the icon next to the automatic-check box. The app delegate performs it.
    var onCheckForUpdates: (() -> Void)?
    /// Removes the rule. The app delegate confirms before doing so.
    var onRemoveRule: (() -> Void)?
    /// Whether HeatGuard starts at login. Set by the app delegate before the window opens.
    var launchAtLogin = false
    /// Applied when the user presses OK and the checkbox differs from `launchAtLogin`.
    var onLaunchAtLoginChanged: ((Bool) -> Void)?
    /// Refreshed by the app delegate when the window opens.
    /// Changing it (for example after an install from this window) updates the row and re-applies the gating at once.
    var ruleState: PasswordlessRuleState = .none {
        didSet {
            updateRuleRow()
            updateEnablement()
        }
    }
    /// AI tools running when the window opens, shown in the gray note under "AI 使用中時自動開啟".
    var detectedAINames: [String] = []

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
    private let languagePopup = NSPopUpButton()

    private let autoEnabled = NSButton(checkboxWithTitle: L("settings.auto.enable"), target: nil, action: nil)
    private lazy var detectedCaption: NSTextField = caption("")
    private let autoOffChecked = NSButton(checkboxWithTitle: L("settings.auto.turnOff"), target: nil, action: nil)
    private let claudeCodeChecked = NSButton(checkboxWithTitle: L("settings.auto.claudeCode"), target: nil, action: nil)
    private let codexChecked = NSButton(checkboxWithTitle: L("settings.auto.codex"), target: nil, action: nil)
    private let hermesChecked = NSButton(checkboxWithTitle: L("settings.auto.hermes"), target: nil, action: nil)
    private let ollamaChecked = NSButton(checkboxWithTitle: L("settings.auto.ollama"), target: nil, action: nil)
    private let antigravityChecked = NSButton(checkboxWithTitle: L("settings.auto.antigravity"), target: nil, action: nil)
    private let cursorChecked = NSButton(checkboxWithTitle: L("settings.auto.cursor"), target: nil, action: nil)
    private let windsurfChecked = NSButton(checkboxWithTitle: L("settings.auto.windsurf"), target: nil, action: nil)
    private let vscodeChecked = NSButton(checkboxWithTitle: L("settings.auto.vscode"), target: nil, action: nil)
    /// Grey hint shown while the passwordless rule is not complete and automation is gated.
    private lazy var ruleRequiredCaption: NSTextField = caption(L("settings.auto.requiresRule"))

    private let notifyEnabled = NSButton(checkboxWithTitle: L("settings.notify"), target: nil, action: nil)
    private let ruleStatusLabel = NSTextField(labelWithString: "")
    private let ruleButton = NSButton(title: "", target: nil, action: nil)

    private let launchAtLoginChecked = NSButton(checkboxWithTitle: L("settings.launchAtLogin"), target: nil, action: nil)
    private let updateCheckChecked = NSButton(checkboxWithTitle: L("settings.updates.auto"), target: nil, action: nil)
    private let checkUpdatesButton = NSButton(title: "", target: nil, action: nil)
    private let autoTimerChecked = NSButton(checkboxWithTitle: L("settings.autoTimer"), target: nil, action: nil)
    private let lastStopLabel = NSTextField(wrappingLabelWithString: "")

    private let resetThresholdsButton = NSButton(title: L("button.reset"), target: nil, action: nil)

    override init() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 560),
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

        let cancel = NSButton(title: L("button.cancel"), target: self, action: #selector(cancel))
        cancel.keyEquivalent = "\u{1b}"
        let confirm = NSButton(title: L("button.confirm"), target: self, action: #selector(confirmSettings))
        confirm.keyEquivalent = "\r"
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let buttons = NSStackView(views: [spacer, cancel, confirm])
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
        let cell = NSTableCellView()
        let label = NSTextField(labelWithString: Pane.allCases[row].title)
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(label)
        cell.textField = label
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -6),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = sidebar.selectedRow
        guard Pane.allCases.indices.contains(row) else { return }
        showPane(Pane.allCases[row])
    }

    // MARK: - Panes

    private func configureControls() {
        // Tag is the index into `LocalizationTable.languageChoices`; names come from `languageMenuName`.
        for (tag, choice) in LocalizationTable.languageChoices.enumerated() {
            languagePopup.addItem(withTitle: LocalizationTable.languageMenuName(choice))
            languagePopup.lastItem?.tag = tag
        }
        // The timer is a checkbox plus a duration; "off" is the unchecked state.
        for option in AutoOffOption.allCases where option != .off {
            timerPopup.addItem(withTitle: option.title)
            timerPopup.lastItem?.tag = option.rawValue
        }
        autoTimerChecked.target = self
        autoTimerChecked.action = #selector(enablementChanged)
        batteryField.alignment = .right
        batteryField.widthAnchor.constraint(equalToConstant: 50).isActive = true
        batteryEnabled.target = self
        batteryEnabled.action = #selector(enablementChanged)
        autoEnabled.target = self
        autoEnabled.action = #selector(enablementChanged)
        ruleButton.bezelStyle = .rounded
        ruleButton.target = self
        ruleButton.action = #selector(ruleButtonPressed)
        let updateTitle = L("settings.updates.manual")
        checkUpdatesButton.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: updateTitle)
        checkUpdatesButton.isBordered = false
        checkUpdatesButton.imagePosition = .imageOnly
        checkUpdatesButton.toolTip = updateTitle
        checkUpdatesButton.setAccessibilityLabel(updateTitle)
        checkUpdatesButton.target = self
        checkUpdatesButton.action = #selector(checkUpdatesPressed)
        resetThresholdsButton.bezelStyle = .rounded
        resetThresholdsButton.target = self
        resetThresholdsButton.action = #selector(resetThresholds)
        autoChildren = [claudeCodeChecked, codexChecked, hermesChecked, ollamaChecked,
                        antigravityChecked, cursorChecked, windsurfChecked, vscodeChecked]
    }

    private func makeGeneralPane() -> NSView {
        pane([
            row([label(L("settings.language")), languagePopup]),
            caption(L("settings.language.restart")),
            launchAtLoginChecked,
            updateCheckRow(),
            divider(),
            row([batteryEnabled, batteryField, label("%")]),
            unpluggedEnabled,
            divider(),
            lastStopLabel,
        ])
    }

    private func makeAutoOpenPane() -> NSView {
        // Two columns: AI command-line tools on the left, editors and apps on the right.
        let grid = NSGridView(views: [
            [claudeCodeChecked, antigravityChecked],
            [codexChecked, cursorChecked],
            [hermesChecked, windsurfChecked],
            [ollamaChecked, vscodeChecked],
        ])
        grid.rowSpacing = 8
        grid.columnSpacing = 24
        // The passwordless rule comes first: everything below it needs the rule to be complete.
        return pane([
            row([label(L("settings.rule.label")), ruleStatusLabel, ruleButton]),
            caption(L("settings.rule.help")),
            divider(),
            ruleRequiredCaption,
            detectedCaption,
            autoEnabled,
            autoOffChecked,
            indent(pane([grid], inset: 0)),
            divider(),
            row([autoTimerChecked, timerPopup]),
        ])
    }

    private func makeSafetyPane() -> NSView {
        pane([
            notifyEnabled,
            caption(L("settings.notify.help")),
        ])
    }

    private func makeAdvancedPane() -> NSView {
        let defaults = AppSettings()
        let titles = [L("settings.cpuYellow"), L("settings.cpuRed"), L("settings.tempYellow"),
                      L("settings.tempRed"), L("settings.samples")]
        // Every input starts right after the longest label, so the column lines up tightly.
        let labelWidth = titles.map { label($0).intrinsicContentSize.width }.max() ?? 0
        func labelView(_ text: String) -> NSTextField {
            let field = label(text)
            field.widthAnchor.constraint(equalToConstant: labelWidth).isActive = true
            return field
        }
        func inputRow(_ title: String, _ key: String, _ value: String) -> NSStackView {
            let stack = NSStackView(views: [labelView(title), numberField(key), defaultLabel(value)])
            stack.orientation = .horizontal
            stack.alignment = .centerY
            stack.spacing = 8
            return stack
        }
        let spacer = NSView()
        spacer.widthAnchor.constraint(equalToConstant: labelWidth).isActive = true
        let reset = NSStackView(views: [spacer, resetThresholdsButton])
        reset.orientation = .horizontal
        reset.alignment = .centerY
        reset.spacing = 8
        return pane([
            caption(L("settings.advanced.help")),
            inputRow(titles[0], "yellowCPU", "\(defaults.yellowCPU)%"),
            inputRow(titles[1], "redCPU", "\(defaults.redCPU)%"),
            inputRow(titles[2], "yellowTemperature", "\(defaults.yellowTemperature)°C"),
            inputRow(titles[3], "redTemperature", "\(defaults.redTemperature)°C"),
            inputRow(titles[4], "consecutiveSamples", "\(defaults.consecutiveSamples)"),
            caption(L("settings.thresholds.help")),
            reset,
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

    /// The grey "預設 …" text shown beside an input.
    private func defaultLabel(_ value: String) -> NSTextField {
        let field = NSTextField(labelWithString: L("settings.default", value))
        field.font = NSFont.systemFont(ofSize: 11)
        field.textColor = .secondaryLabelColor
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
        autoTimerChecked.state = settings.autoOffMinutes > 0 ? .on : .off
        // While the timer is off the popup still needs a real duration to show (2 hours, as before).
        timerPopup.selectItem(withTag: settings.autoOffMinutes > 0 ? settings.autoOffMinutes : AutoOffOption.twoHours.rawValue)
        launchAtLoginChecked.state = launchAtLogin ? .on : .off
        languagePopup.selectItem(withTag: LocalizationTable.languageChoices.firstIndex(of: LocalizationTable.languageOverride) ?? 0)

        autoEnabled.state = settings.autoTriggerEnabled ? .on : .off
        refreshDetectedCaption()
        autoOffChecked.state = settings.autoTriggerTurnOff ? .on : .off
        let watched = Set(settings.autoTriggerItems)
        func checkbox(_ group: [TriggerItem]) -> NSControl.StateValue {
            group.allSatisfy { watched.contains($0.token) } ? .on : .off
        }
        claudeCodeChecked.state = checkbox(TriggerPresets.claudeCode)
        codexChecked.state = checkbox(TriggerPresets.codex)
        hermesChecked.state = checkbox(TriggerPresets.hermes)
        ollamaChecked.state = checkbox(TriggerPresets.ollama)
        antigravityChecked.state = checkbox(TriggerPresets.antigravity)
        cursorChecked.state = checkbox(TriggerPresets.cursor)
        windsurfChecked.state = checkbox(TriggerPresets.windsurf)
        vscodeChecked.state = checkbox(TriggerPresets.vscode)
        let presetTokens = Set(TriggerPresets.all.map(\.token))
        let retired = TriggerPresets.retiredTokens
        preservedCustomTokens = settings.autoTriggerItems.filter { !presetTokens.contains($0) && !retired.contains($0) }

        notifyEnabled.state = settings.notificationsEnabled ? .on : .off
        updateCheckChecked.state = settings.autoUpdateCheckEnabled ? .on : .off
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

    /// Automation (both AI checkboxes, the watch list and the auto-off timer) needs the
    /// passwordless rule to be complete. Without it those controls are greyed out and the
    /// hint says why. Only enablement changes here: checkbox states stay as loaded, so
    /// OK saves exactly what was stored. Battery % is editable only while its checkbox is on.
    private func updateEnablement() {
        let ruleReady = ruleState.canAutomate
        batteryField.isEnabled = batteryEnabled.state == .on
        autoEnabled.isEnabled = ruleReady
        autoOffChecked.isEnabled = ruleReady
        autoTimerChecked.isEnabled = ruleReady
        timerPopup.isEnabled = ruleReady && autoTimerChecked.state == .on
        let watching = ruleReady && (autoEnabled.state == .on || autoOffChecked.state == .on)
        autoChildren.forEach { $0.isEnabled = watching }
        ruleRequiredCaption.isHidden = ruleReady
        refreshDetectedCaption()
    }

    /// Gray note above the AI checkbox: which AI tools were running when the window opened.
    /// Shown only while automatic turn-on is checked and the passwordless rule is complete.
    private func refreshDetectedCaption() {
        detectedCaption.isHidden = autoEnabled.state != .on || !ruleState.canAutomate
        detectedCaption.stringValue = detectedAINames.isEmpty
            ? L("settings.auto.detected.none")
            : L("settings.auto.detected", detectedAINames.joined(separator: ", "))
    }

    /// One button: install when the rule is missing or off-only, remove once it is complete.
    private func updateRuleRow() {
        ruleStatusLabel.stringValue = L(ruleState.labelKey)
        ruleButton.title = L(ruleState == .onAndOff ? "settings.rule.remove" : "settings.rule.install")
    }

    @objc private func enablementChanged() {
        updateEnablement()
    }

    /// The automatic-check box with the manual-check icon right after it.
    private func updateCheckRow() -> NSStackView {
        let stack = NSStackView(views: [updateCheckChecked, checkUpdatesButton])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 6
        return stack
    }

    @objc private func checkUpdatesPressed() {
        onCheckForUpdates?()
    }

    @objc private func ruleButtonPressed() {
        if ruleState == .onAndOff {
            onRemoveRule?()
        } else {
            onInstallRule?()
        }
    }

    /// OK only saves. It never installs or changes the passwordless rule, so no
    /// administrator prompt can appear from an unrelated setting.
    @objc private func confirmSettings() {
        save()
    }

    private func save() {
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
        settings.autoOffMinutes = autoTimerChecked.state == .on ? timerPopup.selectedTag() : 0
        settings.autoTriggerEnabled = autoEnabled.state == .on
        settings.autoTriggerTurnOff = autoOffChecked.state == .on
        settings.notificationsEnabled = notifyEnabled.state == .on
        settings.autoUpdateCheckEnabled = updateCheckChecked.state == .on

        // Presets first, then the custom entries kept from before; duplicates are dropped.
        var watched: [String] = []
        if claudeCodeChecked.state == .on { watched += TriggerPresets.claudeCode.map(\.token) }
        if codexChecked.state == .on { watched += TriggerPresets.codex.map(\.token) }
        if hermesChecked.state == .on { watched += TriggerPresets.hermes.map(\.token) }
        if ollamaChecked.state == .on { watched += TriggerPresets.ollama.map(\.token) }
        if antigravityChecked.state == .on { watched += TriggerPresets.antigravity.map(\.token) }
        if cursorChecked.state == .on { watched += TriggerPresets.cursor.map(\.token) }
        if windsurfChecked.state == .on { watched += TriggerPresets.windsurf.map(\.token) }
        if vscodeChecked.state == .on { watched += TriggerPresets.vscode.map(\.token) }
        watched += preservedCustomTokens
        var seen = Set<String>()
        settings.autoTriggerItems = watched.filter { seen.insert($0).inserted }
        if (settings.autoTriggerEnabled || settings.autoTriggerTurnOff) && settings.autoTriggerItems.isEmpty {
            showValidationError(L("settings.auto.empty"))
            return
        }

        if let validationError = settings.validationError {
            showValidationError(validationError)
            return
        }
        if (launchAtLoginChecked.state == .on) != launchAtLogin {
            onLaunchAtLoginChanged?(launchAtLoginChecked.state == .on)
        }
        settings.save()
        LocalizationTable.languageOverride = LocalizationTable.languageChoices[languagePopup.selectedTag()]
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

    /// Puts the four threshold fields back to their defaults. Nothing is saved until 儲存.
    @objc private func resetThresholds() {
        let defaults = AppSettings()
        fields["yellowCPU"]?.stringValue = String(defaults.yellowCPU)
        fields["redCPU"]?.stringValue = String(defaults.redCPU)
        fields["yellowTemperature"]?.stringValue = String(defaults.yellowTemperature)
        fields["redTemperature"]?.stringValue = String(defaults.redTemperature)
    }

    @objc private func cancel() {
        window.orderOut(nil)
    }
}
