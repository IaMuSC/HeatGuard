import Foundation

/// A very small localization lookup.
///
/// The app intentionally avoids launching through a storyboard or `.strings`
/// asset catalog while still supporting Traditional Chinese and English.
public enum LocalizationTable {
    private static var preferredLanguage: String {
        let preferred = Locale.preferredLanguages.first ?? "en"
        return preferred.lowercased()
    }

    private static var isTraditionalChinese: Bool {
        let language = preferredLanguage
        return language.hasPrefix("zh-hant")
            || language.hasPrefix("zh-tw")
            || language.hasPrefix("zh-hk")
            || language.hasPrefix("zh-mo")
    }

    public static var currentLanguageName: String {
        isTraditionalChinese ? "zh-Hant" : "en"
    }

    private static let zh: [String: String] = [
        "app.name": "合蓋不睡",
        "app.about": "關於",
        "menu.status.enabled": "狀態：🟡 已由其他程式啟用，不會自動關閉",
        "menu.status.enabledOwned": "狀態：🟢 合蓋不睡開啟中",
        "menu.status.disabled": "狀態：⚪️ 已關閉",
        "menu.status.unavailable": "狀態：無法讀取電源狀態",
        "menu.toggle.enable": "開啟合蓋不睡",
        "menu.toggle.disable": "關閉合蓋不睡",
        "menu.monitor": "系統監測",
        "menu.monitor.cpu": "CPU 忙碌度：%@%",
        "menu.monitor.temp": "CPU 溫度：%@",
        "menu.monitor.tempUnavailable": "CPU 溫度：無法讀取",
        "menu.monitor.thermal": "散熱狀態：%@",
        "menu.monitor.battery": "電池：%@",
        "menu.monitor.powerAC": "電源：AC 供電",
        "menu.monitor.powerBattery": "電源：電池供電",
        "menu.monitor.powerUnknown": "電源：未知",
        "menu.autoTimer": "自動關閉倒數",
        "menu.autoTimer.remaining": "剩餘 %@",
        "menu.autoTimer.off": "關閉",
        "menu.autoTimer.stopped": "未開始",
        "menu.autoTimer.otherOwner": "由其他程式啟用，不使用本計時",
        "menu.settings": "設定…",
        "menu.settings.launch": "開機時自動啟動",
        "menu.settings.rule": "安裝免密碼關閉權限…",
        "menu.settings.rule.installed": "安裝免密碼關閉權限…（已安裝）",
        "menu.about": "關於合蓋不睡",
        "menu.sponsor.kofi": "贊助（Ko-fi）",
        "menu.sponsor.local": "贊助（歐付寶・台灣）",
        "menu.quit": "結束",
        "timer.off": "不自動關閉",
        "timer.15": "15 分鐘",
        "timer.30": "30 分鐘",
        "timer.60": "1 小時",
        "timer.120": "2 小時",
        "timer.240": "4 小時",
        "timer.480": "8 小時",
        "thermal.nominal": "正常",
        "thermal.fair": "略高（fair）",
        "thermal.serious": "高溫（serious）",
        "thermal.critical": "危險（critical）",
        "thermal.unknown": "未知",
        "reason.cpu": "CPU 持續高載",
        "reason.temperature": "溫度過高",
        "reason.thermal": "系統散熱壓力過高",
        "reason.battery": "低電量",
        "reason.unplugged": "已拔除 AC 電源",
        "reason.timer": "自動關閉時間已到",
        "warning.overheat": "過熱警告",
        "warning.attention": "合蓋不睡注意",
        "warning.autoOffFailed": "合蓋不睡自動關閉失敗",
        "warning.autoOffFailed.retrying": "仍將於下次檢查時重試。",
        "warning.restoreFailed": "合蓋不睡結束時無法恢復睡眠",
        "warning.restoreFailed.body": "已保留擁有權記錄，下次啟動會再次詢問。",
        "notice.enabled": "合蓋不睡已開啟",
        "notice.disabled": "合蓋不睡已關閉",
        "notice.autoOff": "合蓋不睡已自動關閉",
        "notice.notOwned": "目前 SleepDisabled 不是由合蓋不睡開啟",
        "notice.notOwned.body": "仍可手動關閉，但自動安全機制不會操作這個狀態。",
        "notice.stale": "偵測到未結束的合蓋不睡",
        "notice.stale.body": "上一個擁有者已經結束，但系統仍在封鎖睡眠。",
        "notice.adopted": "已沿用目前的睡眠封鎖狀態",
        "notice.ruleInstalled": "免密碼關閉權限已安裝",
        "notice.ruleMissing": "尚未安裝免密碼關閉權限",
        "error.enabledByOther": "目前由其他程式合蓋不睡，請先手動關閉或採用目前狀態。",
        "error.otherInstance": "另一個合蓋不睡程序仍持有擁有權記錄，請先結束該程序。",
        "error.ruleValidation": "sudoers 檔案驗證失敗。",
        "error.ruleInstall": "無法安裝免密碼關閉權限",
        "error.ruleUnavailable": "無法取得安裝狀態：%@",
        "error.passwordRuleMissing": "免密碼關閉失敗。請安裝免密碼關閉權限，或手動授權關閉。",
        "error.timerSave": "無法儲存自動關閉時間：%@",
        "error.cancelled": "已取消",
        "error.readState": "無法讀取電源狀態，請稍後再試。",
        "button.ok": "好",
        "button.cancel": "取消",
        "button.save": "儲存",
        "button.reset": "回到預設值",
        "button.turnOffNow": "立即關閉",
        "button.keepAdopt": "保留並沿用",
        "button.doNothing": "暫時保留",
        "button.open": "開啟",
        "settings.title": "合蓋不睡設定",
        "settings.cpuYellow": "黃燈：CPU 忙碌度 (%)",
        "settings.cpuRed": "紅燈：CPU 忙碌度 (%)",
        "settings.tempYellow": "黃燈：CPU 溫度 (°C)",
        "settings.tempRed": "紅燈：CPU 溫度 (°C)",
        "settings.samples": "連續次數（每次檢查）",
        "settings.battery": "啟用低電量切斷",
        "settings.batteryCutoff": "低電量切斷 (%)",
        "settings.unplug": "拔除 AC 電源時關閉",
        "settings.autoTimer": "預設自動關閉",
        "settings.invalid": "請檢查欄位是否為允許範圍內的整數。",
        "settings.invalidRelation": "黃燈門檻必須低於紅燈門檻",
        "settings.invalidBattery": "低電量切斷必須是 1–100 之間的整數",
        "settings.saved": "設定已儲存",
        "about.version": "版本 %@（Build %@）",
        "about.license": "MIT License",
        "about.project": "專案連結",
        "about.projectDescription": "GitHub 專案（尚未公開時請由開發者更新網址）",
        "about.macmon": "macmon 由 vladkens（MIT）提供",
        "about.sponsor.kofi": "在 Ko-fi 贊助 HeatGuard",
        "about.sponsor.local": "用歐付寶贊助 HeatGuard（台灣）",
        "about.sponsor.note": "HeatGuard 維持免費；贊助純屬自願，不會解鎖任何功能。",
        "about.macmonLink": "macmon GitHub",
        "about.authors": "Copyright © 2026 IaMuS",
        "auto.on": "合蓋不睡已自動開啟",
        "auto.on.body": "偵測到執行中：%@",
        "auto.off": "合蓋不睡已自動關閉",
        "auto.off.body": "偵測的程式都已結束，並超過 %@ 分鐘寬限期。",
        "auto.skipped": "未自動開啟",
        "auto.cancelled": "自動開啟已取消（未輸入管理員密碼）。",
        "auto.menu.idle": "自動觸發：待命",
        "auto.menu.active": "自動觸發：偵測到 %@",
        "settings.auto.enable": "指定程式執行時自動開啟",
        "settings.auto.cli": "AI 命令列工具（claude、codex、gemini、aider、cursor-agent、ollama）",
        "settings.auto.cursor": "Cursor",
        "settings.auto.antigravity": "Antigravity",
        "settings.auto.windsurf": "Windsurf",
        "settings.auto.vscode": "VS Code（預設關閉）",
        "settings.auto.customLabel": "自訂項目",
        "settings.auto.custom": "逗號分隔。app:名稱 指 GUI App；其餘為命令列程序名稱。",
        "settings.auto.empty": "開啟自動觸發時，請至少選擇一個要監看的程式。",
        "settings.auto.invalid": "自訂項目需為 1–80 個字元，且不可包含「/」。",
        "settings.auto.grace": "最後一個觸發結束後的寬限期",
        "settings.auto.grace.60": "1 分鐘",
        "settings.auto.grace.120": "2 分鐘",
        "settings.auto.grace.300": "5 分鐘",
        "settings.auto.grace.600": "10 分鐘",
        "settings.notify": "顯示通知（自動開關、安全切斷、計時結束）",
        "rule.explain.title": "安裝免密碼關閉權限",
        "rule.explain.message": "這會在 /etc/sudoers.d/heat-guard-off 安裝一條僅允許以下命令的規則：\n\n%@\n\n不會授予其他 root 權限。安裝後，合蓋不睡自動關閉時就不需要重複輸入管理員密碼。",
        "rule.explain.action": "安裝",
        "rule.explain.confirm": "確定要安裝嗎？",
        "rule.explain.confirm.message": "安裝需要在跳出的 AppleScript 對話框中輸入管理員密碼。"
    ]

    private static let en: [String: String] = [
        "app.name": "HeatGuard",
        "app.about": "About",
        "menu.status.enabled": "Status: enabled by another app; auto-off is disabled",
        "menu.status.enabledOwned": "Status: keeping Mac awake",
        "menu.status.disabled": "Status: off",
        "menu.status.unavailable": "Status: unable to read power state",
        "menu.toggle.enable": "Keep awake with lid closed",
        "menu.toggle.disable": "Turn off no-sleep",
        "menu.monitor": "Monitoring",
        "menu.monitor.cpu": "CPU usage: %@%",
        "menu.monitor.temp": "CPU temperature: %@",
        "menu.monitor.tempUnavailable": "CPU temperature: unavailable",
        "menu.monitor.thermal": "Thermal state: %@",
        "menu.monitor.battery": "Battery: %@",
        "menu.monitor.powerAC": "Power: AC",
        "menu.monitor.powerBattery": "Power: battery",
        "menu.monitor.powerUnknown": "Power: unknown",
        "menu.autoTimer": "Auto-off timer",
        "menu.autoTimer.remaining": "Remaining %@",
        "menu.autoTimer.off": "Off",
        "menu.autoTimer.stopped": "Not running",
        "menu.autoTimer.otherOwner": "Enabled elsewhere; HeatGuard timer inactive",
        "menu.settings": "Settings…",
        "menu.settings.launch": "Launch at login",
        "menu.settings.rule": "Install passwordless turn-off rule…",
        "menu.settings.rule.installed": "Install passwordless turn-off rule… (installed)",
        "menu.about": "About HeatGuard",
        "menu.sponsor.kofi": "Sponsor (Ko-fi)",
        "menu.sponsor.local": "Sponsor (O'Pay, Taiwan)",
        "menu.quit": "Quit",
        "timer.off": "Off",
        "timer.15": "15 minutes",
        "timer.30": "30 minutes",
        "timer.60": "1 hour",
        "timer.120": "2 hours",
        "timer.240": "4 hours",
        "timer.480": "8 hours",
        "thermal.nominal": "Nominal",
        "thermal.fair": "Fair",
        "thermal.serious": "Serious",
        "thermal.critical": "Critical",
        "thermal.unknown": "Unknown",
        "reason.cpu": "sustained high CPU",
        "reason.temperature": "high temperature",
        "reason.thermal": "thermal pressure",
        "reason.battery": "low battery",
        "reason.unplugged": "AC power removed",
        "reason.timer": "timer elapsed",
        "warning.overheat": "Overheat warning",
        "warning.attention": "HeatGuard notice",
        "warning.autoOffFailed": "HeatGuard could not turn off automatically",
        "warning.autoOffFailed.retrying": "It will retry at the next check.",
        "warning.restoreFailed": "HeatGuard could not restore sleep on exit",
        "warning.restoreFailed.body": "Ownership was retained; the next launch will ask again.",
        "notice.enabled": "HeatGuard enabled",
        "notice.disabled": "HeatGuard disabled",
        "notice.autoOff": "HeatGuard turned off automatically",
        "notice.notOwned": "SleepDisabled was not enabled by HeatGuard",
        "notice.notOwned.body": "Manual turn-off is allowed; automatic safety cutoffs will not change it.",
        "notice.stale": "An unfinished HeatGuard session was found",
        "notice.stale.body": "The previous owner is gone, but sleep is still disabled.",
        "notice.adopted": "The existing no-sleep state was adopted",
        "notice.ruleInstalled": "Passwordless rule installed",
        "notice.ruleMissing": "Passwordless rule is not installed",
        "error.enabledByOther": "Sleep is disabled by something else. Turn it off manually or adopt the current state.",
        "error.otherInstance": "Another HeatGuard process still owns the power-state record. Quit that process first.",
        "error.ruleValidation": "sudoers file validation failed.",
        "error.ruleInstall": "Could not install the passwordless rule",
        "error.ruleUnavailable": "Could not read rule status: %@",
        "error.passwordRuleMissing": "Passwordless turn-off failed. Install the passwordless rule or authorize manually.",
        "error.timerSave": "Could not save the auto-off timer: %@",
        "error.cancelled": "Canceled",
        "error.readState": "Could not read power state. Try again.",
        "button.ok": "OK",
        "button.cancel": "Cancel",
        "button.save": "Save",
        "button.reset": "Reset",
        "button.turnOffNow": "Turn off now",
        "button.keepAdopt": "Keep and adopt",
        "button.doNothing": "Leave for now",
        "button.open": "Open",
        "settings.title": "HeatGuard Settings",
        "settings.cpuYellow": "Yellow: CPU usage (%)",
        "settings.cpuRed": "Red: CPU usage (%)",
        "settings.tempYellow": "Yellow: CPU temperature (°C)",
        "settings.tempRed": "Red: CPU temperature (°C)",
        "settings.samples": "Consecutive checks",
        "settings.battery": "Enable low-battery cutoff",
        "settings.batteryCutoff": "Low-battery cutoff (%)",
        "settings.unplug": "Turn off when AC is removed",
        "settings.autoTimer": "Default auto-off",
        "settings.invalid": "Check that each field contains an integer within its allowed range.",
        "settings.invalidRelation": "Yellow thresholds must be below red thresholds",
        "settings.invalidBattery": "Low-battery cutoff must be an integer from 1 to 100",
        "settings.saved": "Settings saved",
        "about.version": "Version %@ (Build %@)",
        "about.license": "MIT License",
        "about.project": "Project link",
        "about.projectDescription": "GitHub project (developer should update this before a public release)",
        "about.macmon": "macmon by vladkens (MIT)",
        "about.sponsor.kofi": "Sponsor HeatGuard on Ko-fi",
        "about.sponsor.local": "Sponsor HeatGuard via 歐付寶 / O'Pay (Taiwan)",
        "about.sponsor.note": "HeatGuard stays free. Sponsoring is optional and unlocks nothing.",
        "about.macmonLink": "macmon on GitHub",
        "about.authors": "Copyright © 2026 IaMuS",
        "auto.on": "HeatGuard turned on automatically",
        "auto.on.body": "Detected running: %@",
        "auto.off": "HeatGuard turned off automatically",
        "auto.off.body": "The watched apps and tools have all exited, past the %@-minute grace period.",
        "auto.skipped": "HeatGuard did not turn on automatically",
        "auto.cancelled": "Automatic turn-on was cancelled (no administrator password entered).",
        "auto.menu.idle": "Auto-trigger: waiting",
        "auto.menu.active": "Auto-trigger: detected %@",
        "settings.auto.enable": "Turn on automatically while a selected app or tool runs",
        "settings.auto.cli": "AI command-line tools (claude, codex, gemini, aider, cursor-agent, ollama)",
        "settings.auto.cursor": "Cursor",
        "settings.auto.antigravity": "Antigravity",
        "settings.auto.windsurf": "Windsurf",
        "settings.auto.vscode": "VS Code (off by default)",
        "settings.auto.customLabel": "Custom items",
        "settings.auto.custom": "Comma-separated. app:Name for a GUI app; anything else is a command-line process name.",
        "settings.auto.empty": "Select at least one app or tool to watch before enabling automatic turn-on.",
        "settings.auto.invalid": "Custom entries must be 1–80 characters and must not contain “/”.",
        "settings.auto.grace": "Grace period after the last trigger exits",
        "settings.auto.grace.60": "1 minute",
        "settings.auto.grace.120": "2 minutes",
        "settings.auto.grace.300": "5 minutes",
        "settings.auto.grace.600": "10 minutes",
        "settings.notify": "Show notifications (automatic on/off, safety cutoffs, timer)",
        "rule.explain.title": "Install passwordless turn-off rule",
        "rule.explain.message": "This installs exactly this rule in /etc/sudoers.d/heat-guard-off:\n\n%@\n\nIt does not grant any other root permission. Once installed, automatic turn-off does not need the administrator password every time.",
        "rule.explain.action": "Install",
        "rule.explain.confirm": "Install this rule?",
        "rule.explain.confirm.message": "Installing requires your administrator password in the AppleScript prompt."
    ]

    public static func text(_ key: String, _ arguments: CustomStringConvertible...) -> String {
        format(key, arguments: arguments)
    }

    public static func format(_ key: String, arguments: [CustomStringConvertible]) -> String {
        var value = table[key] ?? key
        for argument in arguments {
            if let range = value.range(of: "%@") {
                value.replaceSubrange(range, with: String(describing: argument))
            }
        }
        return value
    }

    private static var table: [String: String] {
        isTraditionalChinese ? zh : en
    }

    /// Returns keys missing from either localization table. Used by the self-test.
    public static func missingKeys() -> [String] {
        var missing: [String] = []
        for key in zh.keys where en[key] == nil {
            missing.append(key)
        }
        for key in en.keys where zh[key] == nil {
            missing.append(key)
        }
        return missing.sorted()
    }
}

public func L(_ key: String, _ arguments: CustomStringConvertible...) -> String {
    LocalizationTable.format(key, arguments: arguments)
}

public func LF(_ key: String, _ argument: CustomStringConvertible) -> String {
    L(key, argument)
}

public enum AppLanguage {
    public static var traditionalChinese: Bool {
        LocalizationTable.currentLanguageName == "zh-Hant"
    }
}
