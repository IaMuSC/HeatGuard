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

    /// The language picked in Settings: "" follows the system, otherwise one of `supportedLanguages`.
    public static var languageOverride: String {
        get { Settings.defaults.string(forKey: "appLanguage") ?? "" }
        set { Settings.defaults.set(newValue, forKey: "appLanguage") }
    }

    public static var currentLanguageName: String {
        if supportedLanguages.contains(languageOverride) { return languageOverride }
        if isTraditionalChinese { return "zh-Hant" }
        if preferredLanguage.hasPrefix("ja") { return "ja" }
        if preferredLanguage.hasPrefix("ko") { return "ko" }
        return "en"
    }

    public static let supportedLanguages = ["zh-Hant", "en", "ja", "ko"]

    /// Picker rows in Settings, in order. "" follows the system.
    public static let languageChoices = ["", "zh-Hant", "en", "ja", "ko"]

    /// Label for one picker row. Language names stay in their own script so they are readable from any UI language.
    public static func languageMenuName(_ choice: String) -> String {
        switch choice {
        case "zh-Hant": return "繁體中文"
        case "en": return "English"
        case "ja": return "日本語"
        case "ko": return "한국어"
        default: return L("settings.language.system")
        }
    }

    /// The unformatted string for one language. Used by the self-test, which
    /// must check every table rather than only the current locale.
    public static func rawValue(_ key: String, language: String) -> String {
        let value: String?
        switch language {
        case "zh-Hant": value = zh[key]
        case "ja": value = ja[key]
        case "ko": value = ko[key]
        default: value = en[key]
        }
        return value ?? key
    }

    private static let zh: [String: String] = [
        "app.name": "合蓋不睡",
        "capybara.display": "水豚顯示方式",
        "capybara.display.menuBar": "狀態列",
        "capybara.display.desktop": "桌面小水豚",
        "capybara.display.both": "狀態列與桌面",
        "app.about": "關於",
        "menu.status.active": "狀態：🟢 使用中",
        "menu.status.activeTimer": "狀態：🟢 使用中，%@後自動關閉",
        "menu.status.activeAI": "狀態：🟢 使用中，%@ 結束後自動關閉",
        "menu.status.aiGeneric": "AI",
        "menu.status.disabled": "狀態：⚪️ 已關閉",
        "menu.status.unavailable": "狀態：無法讀取電源狀態",
        "menu.toggle.enable": "開啟合蓋不睡",
        "menu.toggle.disable": "關閉合蓋不睡",
        "menu.monitor": "系統監測",
        "menu.monitor.cpu": "CPU 使用率：%@%",
        "menu.monitor.temp": "CPU 溫度：%@",
        "menu.monitor.tempUnavailable": "CPU 溫度：無法讀取",
        "menu.monitor.thermal": "散熱狀態：%@",
        "menu.monitor.battery": "電池：%@",
        "menu.monitor.powerAC": "電源：AC 供電",
        "menu.monitor.powerBattery": "電源：電池供電",
        "menu.monitor.powerUnknown": "電源：未知",
        "menu.autoTimer.off": "關閉",
        "menu.autoTimer.stopped": "未開始",
        "menu.settings": "設定…",
        "menu.about": "關於合蓋不睡",
        "menu.sponsor.kofi": "贊助（Ko-fi）",
        "menu.sponsor.local": "贊助（歐付寶・台灣）",
        "menu.charity": "公益捐款：芒草心慈善協會",
        "menu.restoreNow": "立即恢復睡眠…",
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
        "warning.verifyMismatch": "系統睡眠狀態與預期不符，請檢查",
        "menu.extendOneHour": "延長 1 小時",
        "warning.noRule.title": "過熱或低電量時，無法自動恢復睡眠",
        "warning.noRule.body": "尚未安裝免密碼權限。合上螢幕後，即使過熱或電量過低，HeatGuard 也無法自動關閉。請勿放進包包。",
        "warning.noRule.install": "安裝權限…",
        "warning.noRule.keep": "仍要開啟",
        "menu.noRuleNotice": "⚠️ 安全自動關閉未啟用",
        "notice.autoOffSoon.title": "合蓋不睡即將自動關閉",
        "notice.autoOffSoon.body": "5 分鐘後恢復睡眠。需要更久可在選單中延長 1 小時。",
        "warning.restoreNeeded": "請點選選單「立即恢復睡眠…」，並輸入一次管理員密碼。",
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
        "notice.ruleInstalled": "免密碼權限已安裝（開啟＋關閉）",
        "notice.ruleMissing": "尚未安裝免密碼權限",
        "notice.ruleOffOnly": "免密碼權限只能關閉，開啟仍需輸入密碼",
        "notice.ruleUpgraded": "免密碼權限已升級（開啟＋關閉）",
        "rule.explain.title": "安裝免密碼權限",
        "rule.explain.message": "這會在 %@ 安裝以下規則：\n\n%@\n\n只允許這兩個 pmset 命令（開啟與關閉），不加任何萬用字元，不會授予其他 root 權限。安裝後，開啟與關閉都不需要輸入密碼。安裝只需要這一次管理員授權。",
        "rule.upgrade.title": "升級免密碼權限",
        "rule.upgrade.message": "你目前安裝的規則只允許「關閉」，所以開啟時仍要輸入管理員密碼。\n\n升級內容（%@）：\n\n%@\n\n升級後開啟也不需要輸入密碼。\n\n如需解除安裝，請自行執行：sudo rm %@",
        "rule.explain.action": "安裝",
        "rule.upgrade.action": "升級",
        "rule.explain.uninstall": "解除安裝：sudo rm %@",
        "error.enabledByOther": "目前由其他程式合蓋不睡，請先手動關閉或採用目前狀態。",
        "error.otherInstance": "另一個合蓋不睡程序仍持有擁有權記錄，請先結束該程序。",
        "error.processStartTime": "無法讀取目前程序的啟動時間，因此未開啟合蓋不睡。",
        "error.ruleValidation": "sudoers 檔案驗證失敗。",
        "error.ruleInstall": "無法安裝免密碼關閉權限",
        "error.ruleUnavailable": "無法取得安裝狀態：%@",
        "error.passwordRuleMissing": "免密碼關閉失敗。請安裝免密碼權限，或手動授權關閉。",
        "error.passwordRuleMissingOn": "自動開啟已略過：尚未安裝可免密碼開啟的權限，因此沒有跳出密碼視窗。請到設定安裝免密碼權限，或手動開啟。",
        "error.timerSave": "無法儲存自動關閉時間：%@",
        "error.cancelled": "已取消",
        "error.readState": "無法讀取電源狀態，請稍後再試。",
        "button.ok": "好",
        "button.cancel": "取消",
        "button.save": "儲存",
        "button.confirm": "確定",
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
        "settings.samples": "連續幾次過熱才自動關閉",
        "settings.samples.help": "每 %@ 秒檢查一次；設 3 代表約 3 × %@ 秒的過熱才會自動關閉。數字越小越快關閉，越大越不會誤判。",
        "settings.battery": "啟用低電量切斷",
        "settings.batteryCutoff": "低電量切斷 (%)",
        "settings.unplug": "拔除 AC 電源時關閉",
        "settings.autoTimer": "自動關閉倒數",
        "settings.launchAtLogin": "開機時自動啟動",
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
        "auto.off.body": "監看的 AI 工具已結束，合蓋不睡已關閉。",
        "auto.skipped": "未自動開啟",
        "auto.menu.idle": "自動觸發：待命",
        "auto.menu.active": "自動觸發：偵測到 %@",
        "settings.auto.enable": "偵測到 AI 工具執行時開啟",
        "settings.auto.turnOff": "AI 工具結束後關閉",
        "settings.auto.requiresRule": "需先安裝免密碼權限才能使用以下自動化功能",
        "settings.auto.detected": "偵測到 %@ 使用中",
        "settings.auto.detected.none": "目前未偵測到 AI 使用中",
        "prompt.aiRunning": "偵測到 %@ 使用中",
        "prompt.timer.title": "合蓋不睡的計時已到",
        "prompt.timer.body": "要延長計時嗎？%@ 秒內未選擇，將恢復睡眠。",
        "prompt.timer.countdown": "%@ 秒後恢復睡眠",
        "prompt.option.extend1": "延長 1 小時",
        "prompt.option.extend2": "延長 2 小時",
        "prompt.option.suspend": "關閉自動計時",
        "prompt.suspend.warning": "關閉後，合蓋不睡會一直保持，直到你手動關閉。",
        "prompt.confirm": "確認",
        "prompt.exit.title": "監看的 AI 工具已結束",
        "prompt.exit.body": "要關閉合蓋不睡嗎？",
        "prompt.exit.countdown": "%@ 秒後關閉合蓋不睡",
        "prompt.option.keep": "繼續保持合蓋不睡",
        "prompt.option.stopNow": "關閉合蓋不睡",
        "notice.aiExited.body": "請在視窗中選擇是否繼續保持合蓋不睡。",
        "hover.unavailable": "無法讀取",
        "hover.sleeping": "休眠中",
        "hover.external": "外部開啟",
        "hover.cpuTemp": "CPU 溫度",
        "hover.cpuLoad": "CPU 使用率",
        "hover.activeTime": "使用時間",
        "hover.autoOff": "自動關閉",
        "hover.remaining": "剩 %@",
        "hover.power": "電源狀態",
        "hover.topCPU": "占用 CPU 前三名",
        "menu.topCPU": "占用 CPU 前三名（點選可結束）",
        "topcpu.confirm.title": "要結束「%@」嗎？",
        "topcpu.confirm.body": "目前占用 CPU %@。未儲存的工作可能遺失，請自行確認後果。",
        "topcpu.confirm.background": "這是在背景執行的程式，結束會中斷它正在做的事。",
        "topcpu.quit": "結束",
        "topcpu.open": "打開 App",
        "topcpu.openMonitor": "打開活動監視器",
        "notice.timerExpired.title": "合蓋不睡的計時已到",
        "notice.timerExpired.body": "請在視窗中選擇是否延長。",
        "prompt.suspended.notice": "已關閉自動計時",
        "prompt.suspended.body": "本次工作階段不會再自動關閉，直到你手動關閉。",
        "settings.auto.claudeCode": "Claude Code",
        "settings.auto.codex": "Codex",
        "settings.auto.hermes": "Hermes",
        "settings.auto.ollama": "Ollama",
        "settings.auto.cursor": "Cursor",
        "settings.auto.antigravity": "Antigravity",
        "settings.auto.windsurf": "Windsurf",
        "settings.auto.vscode": "VS Code（預設關閉）",
        "settings.auto.customLabel": "其他要監看的程式",
        "settings.auto.custom": "以逗號分隔。app:名稱 是 GUI 應用程式（例如 app:Xcode）；沒有前綴的（例如 python）是命令列程序名稱。",
        "settings.auto.empty": "開啟自動觸發時，請至少選擇一個要監看的程式。",
        "settings.auto.invalid": "自訂項目需為 1–80 個字元，且不可包含「/」。",
        "settings.notify": "顯示通知",
        "settings.updates.auto": "自動檢查更新（每天最多一次）",
        "settings.updates.manual": "手動檢查更新",
        "notice.restoreNow.action": "立即恢復睡眠…",
        "rule.without": "沒有這項權限時：手動開啟與關閉都會跳出管理員密碼視窗；自動開啟會略過，不會跳密碼；自動關閉若失敗，會顯示通知與選單提示，你可以點選「立即恢復睡眠…」再輸入密碼。",
        "update.available.title": "發現新版本 %@",
        "update.available.body": "可到發行頁面下載新版。",
        "update.openPage": "前往下載頁面",
        "update.available.installBody": "可以立即下載並更新。會先核對檔案完整性，再重新啟動。",
        "update.install.action": "立即下載並更新",
        "update.install.sleepOn": "請先關閉合蓋不睡，再進行更新。",
        "update.install.confirm.title": "要更新到 HeatGuard %@ 嗎？",
        "update.install.confirm.body": "HeatGuard 會替換目前的 App 並重新啟動。",
        "update.install.confirm.action": "重新啟動並更新",
        "update.install.failed": "更新失敗：%@。你也可以到發行頁面手動下載。",
        "update.reason.network": "無法下載更新檔",
        "update.reason.integrity": "更新檔沒有通過完整性檢查",
        "update.reason.permission": "沒有權限替換目前的 App",
        "update.reason.replace": "無法替換目前的 App",
        "update.upToDate": "目前已是最新版本（%@）。",
        "update.unavailable": "目前無法取得更新資訊，請稍後再試。",
"settings.notify.help": "自動開關、安全切斷與計時結束時通知；失敗時一定會通知。",
        "settings.rule.status.none": "未安裝：開啟與關閉都要輸入密碼",
        "settings.rule.status.offOnly": "只能關閉：開啟仍要輸入密碼",
        "settings.rule.status.onAndOff": "已安裝：開啟與關閉都不需要密碼",
        "settings.tab.general": "一般",
        "settings.tab.autoOpen": "自動開啟",
        "settings.tab.safety": "安全與通知",
        "settings.tab.advanced": "進階",
        "stop.manual": "手動關閉",
        "stop.quit": "退出 App 時還原",
        "stop.logout": "登出或關機時還原",
        "stop.other": "其他原因",
        "stop.retry": "安全切斷（重試中）",
        "stop.autoTrigger": "監看的 AI 工具已結束",
        "settings.lastStop": "上次停止：%@（%@）",
        "settings.lastStop.none": "上次停止：尚無紀錄",
        "settings.battery.inline": "低電量自動關閉",
        "settings.rule.label": "免密碼權限",
        "settings.rule.install": "安裝…",
        "settings.rule.remove": "移除…",
        "settings.rule.help": "安裝或移除時需要輸入一次管理員密碼。未安裝時，開啟與關閉都需要輸入密碼。",
        "settings.advanced.help": "預設值適合大多數情況，通常不需要修改。",
        "settings.thresholds.help": "黃燈：僅預警提醒，不會關閉。\n紅燈：連續達到門檻次數後，自動關閉並恢復睡眠。\nCPU 紅燈只在讀不到溫度時才會關閉。",
        "settings.default": "預設 %@",
        "rule.remove.title": "移除免密碼權限",
        "rule.remove.message": "移除後，開啟與關閉合蓋不睡都需要輸入管理員密碼。\n\n將刪除：%@",
        "rule.remove.action": "移除",
        "notice.ruleRemoved": "免密碼權限已移除",
        "error.ruleRemove": "無法移除免密碼權限",
        "rule.explain.confirm.message": "安裝需要在跳出的 AppleScript 對話框中輸入管理員密碼。",
        "settings.language": "語言",
        "settings.language.system": "跟隨系統",
        "settings.language.restart": "變更語言後，需重新啟動 App 才會完整套用。"
    ]

    private static let en: [String: String] = [
        "app.name": "HeatGuard",
        "capybara.display": "Capybara display",
        "capybara.display.menuBar": "Menu bar",
        "capybara.display.desktop": "Desktop widget",
        "capybara.display.both": "Menu bar and desktop",
        "app.about": "About",
        "menu.status.active": "Status: 🟢 On",
        "menu.status.activeTimer": "Status: 🟢 On, auto-off in %@",
        "menu.status.activeAI": "Status: 🟢 On, auto-off after %@ exits",
        "menu.status.aiGeneric": "AI",
        "menu.status.disabled": "Status: off",
        "menu.status.unavailable": "Status: unable to read power state",
        "menu.toggle.enable": "Keep awake with lid closed",
        "menu.toggle.disable": "Turn off HeatGuard",
        "menu.monitor": "Monitoring",
        "menu.monitor.cpu": "CPU usage: %@%",
        "menu.monitor.temp": "CPU temperature: %@",
        "menu.monitor.tempUnavailable": "CPU temperature: unavailable",
        "menu.monitor.thermal": "Thermal state: %@",
        "menu.monitor.battery": "Battery: %@",
        "menu.monitor.powerAC": "Power: AC",
        "menu.monitor.powerBattery": "Power: battery",
        "menu.monitor.powerUnknown": "Power: unknown",
        "menu.autoTimer.off": "Off",
        "menu.autoTimer.stopped": "Not running",
        "menu.settings": "Settings…",
        "menu.about": "About HeatGuard",
        "menu.sponsor.kofi": "Sponsor (Ko-fi)",
        "menu.sponsor.local": "Sponsor (O'Pay, Taiwan)",
        "menu.charity": "Donate to charity: Homeless Taiwan (芒草心)",
        "menu.restoreNow": "Restore sleep now…",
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
        "warning.verifyMismatch": "System sleep state does not match what HeatGuard set. Please check.",
        "menu.extendOneHour": "Extend 1 hour",
        "warning.noRule.title": "Sleep cannot be restored automatically when overheating or on low battery",
        "warning.noRule.body": "The passwordless rule is not installed. With the lid closed, HeatGuard cannot turn sleep back on automatically if the Mac overheats or the battery runs low. Do not put it in a bag.",
        "warning.noRule.install": "Install permission…",
        "warning.noRule.keep": "Turn on anyway",
        "menu.noRuleNotice": "⚠️ Automatic safety turn-off is not active",
        "notice.autoOffSoon.title": "HeatGuard turns off in 5 minutes",
        "notice.autoOffSoon.body": "Sleep will be restored automatically. Extend 1 hour from the menu if you need more time.",
        "warning.restoreNeeded": "Choose “Restore sleep now…” in the menu and enter your administrator password once.",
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
        "notice.ruleInstalled": "Passwordless permission installed (turn-on + turn-off)",
        "notice.ruleMissing": "Passwordless permission is not installed",
        "notice.ruleOffOnly": "Passwordless permission only allows turn-off; turning on still needs your password",
        "notice.ruleUpgraded": "Passwordless permission upgraded (turn-on + turn-off)",
        "rule.explain.title": "Install passwordless permission",
        "rule.explain.message": "This installs exactly this rule in %@:\n\n%@\n\nOnly these two exact pmset commands are allowed (turn-on and turn-off). No wildcards, no other root permission. Afterwards, turning on and off need no password.\nInstalling needs one administrator authorization.",
        "rule.upgrade.title": "Upgrade passwordless permission",
        "rule.upgrade.message": "Your current rule only allows turn-off, so turning on still asks for your administrator password.\n\nUpgraded rule (%@):\n\n%@\n\nAfter upgrading, turning on needs no password.\n\nTo uninstall later, run yourself: sudo rm %@",
        "rule.explain.action": "Install",
        "rule.upgrade.action": "Upgrade",
        "rule.explain.uninstall": "Uninstall: sudo rm %@",
        "error.enabledByOther": "Sleep is disabled by something else. Turn it off manually or adopt the current state.",
        "error.otherInstance": "Another HeatGuard process still owns the power-state record. Quit that process first.",
        "error.processStartTime": "Could not read this process's start time, so lid-closed sleep prevention was not turned on.",
        "error.ruleValidation": "sudoers file validation failed.",
        "error.ruleInstall": "Could not install the passwordless permission",
        "error.ruleUnavailable": "Could not read rule status: %@",
        "error.passwordRuleMissing": "Passwordless turn-off failed. Install the passwordless permission or authorize manually.",
        "error.passwordRuleMissingOn": "Automatic turn-on skipped: the passwordless turn-on permission is not installed, so no password prompt was shown. Install it in Settings, or turn on manually.",
        "error.timerSave": "Could not save the auto-off timer: %@",
        "error.cancelled": "Canceled",
        "error.readState": "Could not read power state. Try again.",
        "button.ok": "OK",
        "button.cancel": "Cancel",
        "button.save": "Save",
        "button.confirm": "OK",
        "button.reset": "Restore defaults",
        "button.turnOffNow": "Turn off now",
        "button.keepAdopt": "Keep and adopt",
        "button.doNothing": "Leave for now",
        "button.open": "Open",
        "settings.title": "HeatGuard Lid-Closed Sleep Prevention Settings",
        "settings.cpuYellow": "Yellow: CPU usage (%)",
        "settings.cpuRed": "Red: CPU usage (%)",
        "settings.tempYellow": "Yellow: CPU temperature (°C)",
        "settings.tempRed": "Red: CPU temperature (°C)",
        "settings.samples": "Consecutive overheat checks before auto-off",
        "settings.samples.help": "One check every %@ seconds; 3 means about 3 × %@ seconds of overheating before auto-off. Lower is faster, higher avoids false alarms.",
        "settings.battery": "Enable low-battery cutoff",
        "settings.batteryCutoff": "Low-battery cutoff (%)",
        "settings.unplug": "Turn off when AC is removed",
        "settings.autoTimer": "Auto-off timer",
        "settings.launchAtLogin": "Launch at login",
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
        "auto.off.body": "The watched AI tool has exited, and HeatGuard turned sleep prevention off.",
        "auto.skipped": "HeatGuard did not turn on automatically",
        "auto.menu.idle": "Auto-trigger: waiting",
        "auto.menu.active": "Auto-trigger: detected %@",
        "settings.auto.enable": "Turn on when an AI tool is detected running",
        "settings.auto.turnOff": "Turn off after the AI tool exits",
        "settings.auto.requiresRule": "Install the passwordless permission first to use these automatic features.",
        "settings.auto.detected": "Detected %@ running",
        "settings.auto.detected.none": "No AI tool detected right now",
        "prompt.aiRunning": "%@ is running",
        "prompt.timer.title": "Awake timer has run out",
        "prompt.timer.body": "Extend the timer? If you don't choose within %@ seconds, sleep will be restored.",
        "prompt.timer.countdown": "Restoring sleep in %@ s",
        "prompt.option.extend1": "Extend 1 hour",
        "prompt.option.extend2": "Extend 2 hours",
        "prompt.option.suspend": "Turn off auto-timer",
        "prompt.suspend.warning": "After this, the Mac stays awake until you turn it off yourself.",
        "prompt.confirm": "Confirm",
        "prompt.exit.title": "The watched AI tool has exited",
        "prompt.exit.body": "Turn off lid-closed sleep prevention?",
        "prompt.exit.countdown": "Turning off in %@ s",
        "prompt.option.keep": "Keep lid-closed sleep prevention on",
        "prompt.option.stopNow": "Turn off lid-closed sleep prevention",
        "notice.aiExited.body": "Choose in the window whether to keep sleep prevention on.",
        "hover.unavailable": "Unavailable",
        "hover.sleeping": "Sleeping",
        "hover.external": "External",
        "hover.cpuTemp": "CPU Temp",
        "hover.cpuLoad": "CPU Load",
        "hover.activeTime": "Active Time",
        "hover.autoOff": "Auto-off",
        "hover.remaining": "%@ left",
        "hover.power": "Power",
        "hover.topCPU": "Top CPU",
        "menu.topCPU": "Top CPU (click to quit)",
        "topcpu.confirm.title": "Quit “%@”?",
        "topcpu.confirm.body": "It is using %@ of the CPU. Unsaved work may be lost; quit at your own risk.",
        "topcpu.confirm.background": "This runs in the background. Quitting interrupts whatever it is doing.",
        "topcpu.quit": "Quit",
        "topcpu.open": "Open App",
        "topcpu.openMonitor": "Open Activity Monitor",
        "notice.timerExpired.title": "Awake timer has run out",
        "notice.timerExpired.body": "Choose in the window whether to extend.",
        "prompt.suspended.notice": "Auto-timer turned off",
        "prompt.suspended.body": "This session will not turn off automatically until you turn it off yourself.",
        "settings.auto.claudeCode": "Claude Code",
        "settings.auto.codex": "Codex",
        "settings.auto.hermes": "Hermes",
        "settings.auto.ollama": "Ollama",
        "settings.auto.cursor": "Cursor",
        "settings.auto.antigravity": "Antigravity",
        "settings.auto.windsurf": "Windsurf",
        "settings.auto.vscode": "VS Code (off by default)",
        "settings.auto.customLabel": "Other apps to watch",
        "settings.auto.custom": "Comma-separated. app:Name is a GUI app (e.g. app:Xcode); a plain name (e.g. python) is a command-line process name.",
        "settings.auto.empty": "Select at least one app or tool to watch before enabling automatic turn-on.",
        "settings.auto.invalid": "Custom entries must be 1–80 characters and must not contain “/”.",
        "settings.notify": "Show notifications",
        "settings.updates.auto": "Check for updates automatically (at most once a day)",
        "settings.updates.manual": "Check for updates now",
        "notice.restoreNow.action": "Restore sleep now…",
        "rule.without": "Without the permission: turning on and off by hand asks for your administrator password. Automatic turn-on is skipped instead of asking. If an automatic turn-off fails, HeatGuard shows a notice and a menu item, “Restore sleep now…”, which asks for the password when you choose it.",
        "update.available.title": "HeatGuard %@ is available",
        "update.available.body": "Get it from the release page.",
        "update.openPage": "Open Release Page",
        "update.available.installBody": "You can download and install it now. The file is checked before HeatGuard restarts.",
        "update.install.action": "Download and Update Now",
        "update.install.sleepOn": "Turn off sleep prevention first, then update.",
        "update.install.confirm.title": "Update HeatGuard to %@?",
        "update.install.confirm.body": "HeatGuard will replace the current app and restart.",
        "update.install.confirm.action": "Update and Restart",
        "update.install.failed": "Update failed: %@. You can also download it from the release page.",
        "update.reason.network": "the update could not be downloaded",
        "update.reason.integrity": "the update did not pass the integrity check",
        "update.reason.permission": "HeatGuard may not replace the current app",
        "update.reason.replace": "the current app could not be replaced",
        "update.upToDate": "You have the latest version (%@).",
        "update.unavailable": "Update information is unavailable right now. Try again later.",
        "settings.notify.help": "Notifies on automatic on/off, safety cutoffs and timer end; failures are always shown.",
        "settings.rule.status.none": "Not installed: turning on and off both need your password",
        "settings.rule.status.offOnly": "Turn-off only: turning on still needs your password",
        "settings.rule.status.onAndOff": "Installed: turning on and off need no password",
        "settings.tab.general": "General",
        "settings.tab.autoOpen": "Auto-turn-on",
        "settings.tab.safety": "Safety & Notifications",
        "settings.tab.advanced": "Advanced",
        "stop.manual": "Turned off manually",
        "stop.quit": "Restored when HeatGuard quit",
        "stop.logout": "Restored at logout or shutdown",
        "stop.other": "Other reason",
        "stop.retry": "Safety cutoff (retrying)",
        "stop.autoTrigger": "Watched AI tool exited",
        "settings.lastStop": "Last stop: %@ (%@)",
        "settings.lastStop.none": "Last stop: none yet",
        "settings.battery.inline": "Turn off at low battery",
        "settings.rule.label": "Passwordless permission",
        "settings.rule.install": "Install…",
        "settings.rule.remove": "Remove…",
        "settings.rule.help": "Installing or removing asks for your administrator password once. Until installed, turning on and off both ask for your password.",
        "settings.advanced.help": "The defaults suit most people. You rarely need to change them.",
        "settings.thresholds.help": "Yellow: warning only; it never turns sleep prevention off.\nRed: after the consecutive-check count is reached, sleep prevention turns off and sleep is restored.\nThe red CPU level turns it off only when temperature cannot be read.",
        "settings.default": "Default %@",
        "rule.remove.title": "Remove passwordless permission",
        "rule.remove.message": "After removal, turning on and off will ask for your administrator password.\n\nThis deletes: %@",
        "rule.remove.action": "Remove",
        "notice.ruleRemoved": "Passwordless permission removed",
        "error.ruleRemove": "Could not remove the passwordless permission",
        "rule.explain.confirm.message": "Installing requires your administrator password in the AppleScript prompt.",
        "settings.language": "Language",
        "settings.language.system": "Follow system",
        "settings.language.restart": "Restart the app to fully apply a language change."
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
        rawTable(for: currentLanguageName)
    }

    private static func rawTable(for language: String) -> [String: String] {
        switch language {
        case "zh-Hant": return zh
        case "ja": return ja
        case "ko": return ko
        default: return en
        }
    }

    /// Returns keys that differ from the zh table in any language. Used by the self-test.
    public static func missingKeys() -> [String] {
        var missing: [String] = []
        for language in supportedLanguages {
            let table = rawTable(for: language)
            for key in zh.keys where table[key] == nil {
                missing.append("\(language):\(key)")
            }
            for key in table.keys where zh[key] == nil {
                missing.append("\(language):\(key)")
            }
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
