import Cocoa

final class SettingsWindowController: NSObject {
    let window: NSWindow
    var onSave: ((AppSettings) -> Void)?
    private var fields: [String: NSTextField] = [:]
    private let batteryEnabled = NSButton(checkboxWithTitle: L("settings.battery"), target: nil, action: nil)
    private let unpluggedEnabled = NSButton(checkboxWithTitle: L("settings.unplug"), target: nil, action: nil)
    private let timerPopup = NSPopUpButton()
    private let autoEnabled = NSButton(checkboxWithTitle: L("settings.auto.enable"), target: nil, action: nil)
    private let cliChecked = NSButton(checkboxWithTitle: L("settings.auto.cli"), target: nil, action: nil)
    private let cursorChecked = NSButton(checkboxWithTitle: L("settings.auto.cursor"), target: nil, action: nil)
    private let antigravityChecked = NSButton(checkboxWithTitle: L("settings.auto.antigravity"), target: nil, action: nil)
    private let windsurfChecked = NSButton(checkboxWithTitle: L("settings.auto.windsurf"), target: nil, action: nil)
    private let vscodeChecked = NSButton(checkboxWithTitle: L("settings.auto.vscode"), target: nil, action: nil)
    private let customField = NSTextField(string: "")
    private let gracePopup = NSPopUpButton()
    private let notifyEnabled = NSButton(checkboxWithTitle: L("settings.notify"), target: nil, action: nil)

    override init() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 640),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = L("settings.title")
        window.isReleasedWhenClosed = false
        super.init()

        let grid = NSGridView(numberOfColumns: 2, rows: 0)
        grid.rowSpacing = 9
        grid.columnSpacing = 14
        addNumberRow(grid, key: "yellowCPU", label: "settings.cpuYellow", width: 72)
        addNumberRow(grid, key: "redCPU", label: "settings.cpuRed", width: 72)
        addNumberRow(grid, key: "yellowTemperature", label: "settings.tempYellow", width: 72)
        addNumberRow(grid, key: "redTemperature", label: "settings.tempRed", width: 72)
        addNumberRow(grid, key: "consecutiveSamples", label: "settings.samples", width: 72)
        addNumberRow(grid, key: "batteryCutoffPercent", label: "settings.batteryCutoff", width: 72)
        grid.addRow(with: [batteryEnabled, NSView()])
        grid.addRow(with: [unpluggedEnabled, NSView()])

        timerPopup.addItems(withTitles: AutoOffOption.allCases.map { L("timer.\($0.rawValue)") })
        for (index, option) in AutoOffOption.allCases.enumerated() { timerPopup.item(at: index)?.tag = option.rawValue }
        grid.addRow(with: [NSTextField(labelWithString: L("settings.autoTimer")), timerPopup])

        grid.addRow(with: [autoEnabled, NSView()])
        for box in [cliChecked, cursorChecked, antigravityChecked, windsurfChecked, vscodeChecked] {
            grid.addRow(with: [box, NSView()])
        }
        customField.placeholderString = "app:Name, process"
        customField.toolTip = L("settings.auto.custom")
        customField.widthAnchor.constraint(equalToConstant: 220).isActive = true
        grid.addRow(with: [NSTextField(labelWithString: L("settings.auto.customLabel")), customField])
        for seconds in [60, 120, 300, 600] {
            gracePopup.addItem(withTitle: L("settings.auto.grace.\(seconds)"))
            gracePopup.lastItem?.tag = seconds
        }
        grid.addRow(with: [NSTextField(labelWithString: L("settings.auto.grace")), gracePopup])
        grid.addRow(with: [notifyEnabled, NSView()])

        let save = NSButton(title: L("button.save"), target: self, action: #selector(saveSettings))
        save.keyEquivalent = "\r"
        let reset = NSButton(title: L("button.reset"), target: self, action: #selector(resetDefaults))
        let cancel = NSButton(title: L("button.cancel"), target: self, action: #selector(cancel))
        cancel.keyEquivalent = "\u{1b}"
        let buttons = NSStackView(views: [reset, NSView(), cancel, save])
        buttons.orientation = .horizontal
        buttons.distribution = .fill
        let root = NSStackView(views: [grid, buttons])
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 22
        root.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        buttons.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -40).isActive = true
        window.contentView = root
        window.center()
    }

    private func addNumberRow(_ grid: NSGridView, key: String, label: String, width: CGFloat) {
        let field = NSTextField(string: "")
        field.alignment = .right
        field.widthAnchor.constraint(equalToConstant: width).isActive = true
        fields[key] = field
        grid.addRow(with: [NSTextField(labelWithString: L(label)), field])
    }

    func show() {
        loadFields(AppSettings.load())
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func loadFields(_ settings: AppSettings) {
        fields["yellowCPU"]?.stringValue = String(settings.yellowCPU)
        fields["redCPU"]?.stringValue = String(settings.redCPU)
        fields["yellowTemperature"]?.stringValue = String(settings.yellowTemperature)
        fields["redTemperature"]?.stringValue = String(settings.redTemperature)
        fields["consecutiveSamples"]?.stringValue = String(settings.consecutiveSamples)
        fields["batteryCutoffPercent"]?.stringValue = String(settings.batteryCutoffPercent)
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
        customField.stringValue = settings.autoTriggerItems
            .filter { !presetTokens.contains($0) }
            .compactMap { TriggerItem.parse($0) }
            .map { item -> String in
                if case .app = item { return item.token }
                return item.displayName
            }
            .joined(separator: ", ")
        if !gracePopup.selectItem(withTag: settings.autoTriggerGraceSeconds) {
            gracePopup.selectItem(withTag: 120)
        }
        notifyEnabled.state = settings.notificationsEnabled ? .on : .off
    }

    @objc private func saveSettings() {
        func integer(_ key: String) -> Int? { Int(fields[key]?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") }
        guard var settings = Optional(AppSettings()),
              let yellowCPU = integer("yellowCPU"),
              let redCPU = integer("redCPU"),
              let yellowTemperature = integer("yellowTemperature"),
              let redTemperature = integer("redTemperature"),
              let consecutiveSamples = integer("consecutiveSamples"),
              let batteryCutoffPercent = integer("batteryCutoffPercent") else {
            showValidationError(L("settings.invalid"))
            return
        }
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
        settings.notificationsEnabled = notifyEnabled.state == .on
        settings.autoTriggerGraceSeconds = gracePopup.selectedTag()

        // Presets first, then custom entries; duplicates are dropped.
        var watched: [TriggerItem] = []
        if cliChecked.state == .on { watched += TriggerPresets.aiCLI }
        if cursorChecked.state == .on { watched += TriggerPresets.cursor }
        if antigravityChecked.state == .on { watched += TriggerPresets.antigravity }
        if windsurfChecked.state == .on { watched += TriggerPresets.windsurf }
        if vscodeChecked.state == .on { watched += TriggerPresets.vscode }
        for segment in customField.stringValue.split(separator: ",") {
            let text = segment.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { continue }
            guard let item = TriggerItem.parse(text) else {
                showValidationError(L("settings.auto.invalid"))
                return
            }
            watched.append(item)
        }
        var seen = Set<String>()
        settings.autoTriggerItems = watched.map(\.token).filter { seen.insert($0).inserted }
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

    @objc private func resetDefaults() { loadFields(AppSettings()) }
    @objc private func cancel() { window.orderOut(nil) }
}
