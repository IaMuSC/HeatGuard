import Cocoa
import ServiceManagement

// MARK: - 設定（UserDefaults，可手動輸入或回到預設值）

enum Key: String, CaseIterable {
    case yellowBusy, redBusy, yellowTemp, redTemp, samples
    var title: String {
        switch self {
        case .yellowBusy: return "黃燈：CPU 忙碌度 (%)"
        case .redBusy:    return "紅燈：CPU 忙碌度 (%)"
        case .yellowTemp: return "黃燈：CPU 溫度 (°C)"
        case .redTemp:    return "紅燈：CPU 溫度 (°C)"
        case .samples:    return "連續次數（每 30 秒一次）"
        }
    }
    var range: ClosedRange<Int> {
        switch self {
        case .yellowBusy, .redBusy: return 1...100
        case .yellowTemp, .redTemp: return 30...110
        case .samples: return 1...10
        }
    }
    var defaultValue: Int {
        switch self {
        case .yellowBusy: return 75
        case .redBusy: return 85
        case .yellowTemp: return 65
        case .redTemp: return 80
        case .samples: return 3
        }
    }
}

func setting(_ k: Key) -> Int {
    (UserDefaults.standard.object(forKey: k.rawValue) as? Int) ?? k.defaultValue
}

// MARK: - 系統讀取

@discardableResult
func run(_ path: String, _ args: [String]) -> (status: Int32, out: String, err: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let o = Pipe(), e = Pipe()
    p.standardOutput = o
    p.standardError = e
    do { try p.run() } catch { return (-1, "", "\(error)") }
    let out = o.fileHandleForReading.readDataToEndOfFile()
    let err = e.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: out, as: UTF8.self), String(decoding: err, as: UTF8.self))
}

func sleepDisabled() -> Bool {
    let out = run("/usr/bin/pmset", ["-g"]).out
    for line in out.split(separator: "\n") where line.contains("SleepDisabled") {
        return line.split(whereSeparator: { $0 == " " || $0 == "\t" }).last.map(String.init) == "1"
    }
    return false
}

func cpuBusy() -> Int? {
    let out = run("/usr/bin/top", ["-l", "2", "-n", "0", "-s", "1"]).out
    guard let line = out.split(separator: "\n").last(where: { $0.hasPrefix("CPU usage") }) else { return nil }
    let toks = line.split(separator: " ")
    guard let i = toks.firstIndex(of: "idle"), i > 0,
          let idle = Double(String(toks[i - 1]).replacingOccurrences(of: "%", with: "")) else { return nil }
    return Int((100 - idle).rounded())
}

func macmonPath() -> String? {
    let bundled = Bundle.main.path(forResource: "macmon", ofType: nil)
    let candidates = [bundled, "/opt/homebrew/bin/macmon", "/usr/local/bin/macmon"].compactMap { $0 }
    return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
}

func cpuTemp() -> Double? {
    guard let m = macmonPath() else { return nil }
    let out = run(m, ["pipe", "-s", "1", "-i", "1000"]).out
    guard let line = out.split(separator: "\n").first,
          let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
          let temp = obj["temp"] as? [String: Any],
          let t = temp["cpu_temp_avg"] as? Double else { return nil }
    return t
}

/// 0 = 無警告，1 = 有熱警告，2 = 嚴重
func thermalLevel() -> Int {
    let lines = run("/usr/bin/pmset", ["-g", "therm"]).out
        .split(separator: "\n").filter { $0.lowercased().contains("thermal") }
    if lines.isEmpty || lines.contains(where: { $0.contains("No thermal warning") }) { return 0 }
    return lines.contains(where: { $0.lowercased().contains("critical") }) ? 2 : 1
}

// MARK: - 切換睡眠（開啟需密碼；關閉使用只允許 0 的免密碼規則）

enum SetResult { case ok, cancelled, failed(String) }

func setSleep(_ on: Bool, allowPrompt: Bool) -> SetResult {
    if !on {
        if run("/usr/bin/sudo", ["-n", "/usr/bin/pmset", "-a", "disablesleep", "0"]).status == 0 { return .ok }
        if !allowPrompt { return .failed("免密碼關閉失敗") }
    }
    let v = on ? "1" : "0"
    let script = "do shell script \"/usr/bin/pmset -a disablesleep \(v)\" with administrator privileges"
    let r = run("/usr/bin/osascript", ["-e", script])
    if r.status == 0 { return .ok }
    if r.err.contains("-128") { return .cancelled }
    return .failed(r.err.trimmingCharacters(in: .whitespacesAndNewlines))
}

func notify(_ title: String, _ body: String) {
    run("/usr/bin/osascript", ["-e", "display notification \"\(body)\" with title \"\(title)\""])
}

func alert(_ message: String) {
    let a = NSAlert()
    a.messageText = message
    a.runModal()
}

// MARK: - 設定視窗

final class SettingsController: NSObject {
    let window: NSWindow
    private var fields: [Key: NSTextField] = [:]

    override init() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 230),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "合蓋不睡 設定"
        window.isReleasedWhenClosed = false
        super.init()

        let grid = NSGridView(numberOfColumns: 2, rows: 0)
        grid.rowSpacing = 10
        grid.columnSpacing = 12
        for k in Key.allCases {
            let label = NSTextField(labelWithString: k.title)
            let field = NSTextField(string: String(setting(k)))
            field.alignment = .right
            field.widthAnchor.constraint(equalToConstant: 80).isActive = true
            fields[k] = field
            grid.addRow(with: [label, field])
        }

        let save = NSButton(title: "儲存", target: self, action: #selector(save))
        save.keyEquivalent = "\r"
        let reset = NSButton(title: "回到預設值", target: self, action: #selector(resetDefaults))
        let cancel = NSButton(title: "取消", target: self, action: #selector(cancel))
        cancel.keyEquivalent = "\u{1b}"
        let buttons = NSStackView(views: [reset, NSView(), cancel, save])
        buttons.orientation = .horizontal
        buttons.distribution = .fill

        let root = NSStackView(views: [grid, buttons])
        root.orientation = .vertical
        root.alignment = .leading
        root.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        root.spacing = 20
        buttons.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -40).isActive = true
        window.contentView = root
        window.center()
    }

    func show() {
        for k in Key.allCases { fields[k]?.stringValue = String(setting(k)) }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func save() {
        var values: [Key: Int] = [:]
        for k in Key.allCases {
            let text = fields[k]?.stringValue.trimmingCharacters(in: .whitespaces) ?? ""
            guard let v = Int(text), k.range.contains(v) else {
                alert("\(k.title) 必須是 \(k.range.lowerBound)–\(k.range.upperBound) 之間的整數")
                return
            }
            values[k] = v
        }
        if values[.yellowBusy]! >= values[.redBusy]! || values[.yellowTemp]! >= values[.redTemp]! {
            alert("黃燈門檻必須低於紅燈門檻")
            return
        }
        for (k, v) in values { UserDefaults.standard.set(v, forKey: k.rawValue) }
        window.orderOut(nil)
    }

    @objc private func resetDefaults() {
        for k in Key.allCases { fields[k]?.stringValue = String(k.defaultValue) }
    }

    @objc private func cancel() { window.orderOut(nil) }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var item: NSStatusItem!
    private let menu = NSMenu()
    private let queue = DispatchQueue(label: "heatguard.sample")
    private var timer: Timer?
    private var settings: SettingsController?
    private var sampling = false
    private var yelCPU = 0, redCPU = 0, yelTemp = 0, redTemp = 0
    private var alertLevel = 0   // 0 正常、1 黃燈、2 紅燈（已自動關閉）

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menu.delegate = self
        item.menu = menu
        refreshIcon()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.sample() }
        sample()
    }

    func menuWillOpen(_ menu: NSMenu) { rebuildMenu(); refreshIcon() }

    private func rebuildMenu() {
        menu.removeAllItems()
        let on = sleepDisabled()
        let status = NSMenuItem(title: on ? "狀態：🟢 合蓋不睡開啟中" : "狀態：⚪️ 已關閉", action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())
        let toggle = NSMenuItem(title: on ? "關閉合蓋不睡" : "開啟合蓋不睡", action: #selector(toggle), keyEquivalent: "t")
        toggle.target = self
        menu.addItem(toggle)
        menu.addItem(.separator())
        let prefs = NSMenuItem(title: "設定…", action: #selector(openSettings), keyEquivalent: ",")
        prefs.target = self
        menu.addItem(prefs)
        let login = NSMenuItem(title: "開機時自動啟動", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "結束", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func refreshIcon() {
        let on = sleepDisabled()
        let image = NSImage(systemSymbolName: on ? "cup.and.saucer.fill" : "cup.and.saucer",
                            accessibilityDescription: "合蓋不睡")
        image?.isTemplate = true
        item.button?.image = image
        item.button?.title = alertLevel == 1 ? " 🟡" : (alertLevel == 2 ? " 🔴" : "")
        item.button?.toolTip = on ? "合蓋不睡：開啟中" : "合蓋不睡：已關閉"
    }

    private func resetCounters() { yelCPU = 0; redCPU = 0; yelTemp = 0; redTemp = 0 }

    @objc private func toggle() {
        let want = !sleepDisabled()
        queue.async {
            let r = setSleep(want, allowPrompt: true)
            DispatchQueue.main.async {
                switch r {
                case .ok: notify("合蓋不睡", want ? "已開啟" : "已關閉")
                case .cancelled: break
                case .failed(let m): alert("切換失敗：\(m)")
                }
                self.resetCounters()
                self.alertLevel = 0
                self.refreshIcon()
                self.rebuildMenu()
            }
        }
    }

    @objc private func openSettings() {
        if settings == nil { settings = SettingsController() }
        settings?.show()
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            alert("無法變更開機啟動：\(error.localizedDescription)")
        }
        rebuildMenu()
    }

    // 每 30 秒取樣一次；合蓋不睡關閉時不取樣
    private func sample() {
        guard !sampling else { return }
        sampling = true
        queue.async {
            guard sleepDisabled() else {
                DispatchQueue.main.async {
                    self.sampling = false
                    self.resetCounters()
                    self.alertLevel = 0
                    self.refreshIcon()
                }
                return
            }
            let busy = cpuBusy() ?? 0
            let temp = cpuTemp() ?? 0
            let therm = thermalLevel()
            DispatchQueue.main.async { self.evaluate(busy: busy, temp: temp, therm: therm) }
        }
    }

    private func evaluate(busy: Int, temp: Double, therm: Int) {
        sampling = false
        let n = setting(.samples)
        func bump(_ c: inout Int, _ hit: Bool) -> Int { c = hit ? c + 1 : 0; return c }
        let cr = bump(&redCPU, busy >= setting(.redBusy))
        let cy = bump(&yelCPU, busy >= setting(.yellowBusy))
        let tr = bump(&redTemp, temp >= Double(setting(.redTemp)))
        let ty = bump(&yelTemp, temp >= Double(setting(.yellowTemp)))
        let reading = "CPU \(busy)% · \(Int(temp))°C"

        if therm == 2 || cr >= n || tr >= n {
            let reason = therm == 2 ? "熱狀態嚴重 · \(Int(temp))°C" : reading
            autoOff(reason: reason)
            return
        }
        if therm >= 1 || cy >= n || ty >= n {
            if alertLevel != 1 {
                alertLevel = 1
                notify("🟡 合蓋不睡注意", "\(reading)，接近過熱，請留意")
            }
        } else {
            alertLevel = 0
        }
        refreshIcon()
    }

    private func autoOff(reason: String) {
        sampling = true
        queue.async {
            let r = setSleep(false, allowPrompt: false)
            DispatchQueue.main.async {
                self.sampling = false
                self.resetCounters()
                self.alertLevel = 2
                if case .ok = r {
                    notify("🔴 合蓋不睡已自動關閉", "\(reason)，已恢復正常睡眠")
                } else {
                    notify("🔴 過熱警告", "自動關閉失敗，請手動關閉合蓋不睡（\(reason)）")
                }
                self.refreshIcon()
                self.rebuildMenu()
            }
        }
    }
}

// MARK: - 進入點

if CommandLine.arguments.contains("--sample") {
    print("sleepDisabled=\(sleepDisabled()) busy=\(cpuBusy() ?? -1) temp=\(cpuTemp().map { String($0) } ?? "nil") therm=\(thermalLevel())")
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
