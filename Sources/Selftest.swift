import CoreServices
import Foundation

/// Testable self-check used by `--selftest` and `tests/run-tests.sh`.
/// It never touches a real power backend, never runs `pmset`, never runs `sudo`,
/// and never changes macOS sleep settings.
public enum SelfTest {
    private static var failures: [String] = []

    /// Runs every check against a private, empty preferences suite. The user's real
    /// preferences are never read or written, so the result does not depend on them.
    public static func run() -> Int {
        let suiteName = "com.heatguard.selftest.\(UUID().uuidString)"
        guard let suite = UserDefaults(suiteName: suiteName) else {
            print("SELFTEST FAIL: could not create the isolated preferences suite")
            return 1
        }
        let realDefaults = Settings.defaults
        Settings.defaults = suite
        defer {
            Settings.defaults = realDefaults
            suite.removePersistentDomain(forName: suiteName)
        }
        return runChecks()
    }

    private static func runChecks() -> Int {
        failures.removeAll()
        Settings.registerDefaults()

        testLocalization()
        testPowerStateParsing()
        testSettingsValidation()
        testEscaping()
        testSudoersGeneration()
        testSudoersRuleNameAndCommand()
        testPasswordlessRuleStates()
        testStatusIconMapping()
        testCapybaraModel()
        testSettingsLabelClarity()
        testEnableRefreshesStatusIcon()
        testInFlightSampleCannotUndoEnable()
        testClosedStateKeepsCPUAndTemperature()
        testMenuUpdatePolicy()
        testSafetyRulePolicy()
        testUpdateReplacement()
        testSafetyPolicy()
        testCPULoadNeedsNoTemperature()
        testIdleDetection()
        testSponsorLinkRules()
        testDisplayAwakeAndLastStop()
        testSanitizedSettingsKeepValidValues()
        testAutoTriggerRules()
        testMacmonTemperatureParsing()
        testOwnershipStartTimeValidation()
        testOwnershipAndRestore()
        testAutoOffExtensionAddsOneHour()
        testAllRestoreTriggers()
        testAutomaticOffDoesNotPrompt()
        testFailedAutomaticOffIsNotRetriedEverySample()
        testUpdateCheckerRules()
        testCharityLink()
        testNeverDisableForeignState()
        testStaleMarkerOptions()
        testRemovedAutoCancelledKey()
        testExactSudoersMatching()
        testUnavailableReadingIsNotOnOrOff()
        testWakeResetsSafetyCounters()
        testRestoreNeverPromptsAndKeepsRecord()
        testTerminationPolicy()
        testSampleGateAbandonsStuckSample()
        testOwnershipRefusesUnknownStartTime()
        testProcessRunnerTimeoutFinishes()
        testAutoOffFailureDoesNotRepeatPrompt()
        testAdoptRestartsCountdown()
        testRuleGatesAutomation()
        testRuntimeRuleGating()
        testAutoOffDefaultIsOffAndIsolated()
        testGraceAndOldPromptKeysRemoved()
        testPromptChoicesAndCountdownKeys()
        testMenuStatusAndSettingsHintKeys()

        if failures.isEmpty {
            print("SELFTEST PASS: all checks passed")
            return 0
        }
        print("SELFTEST FAIL:")
        for failure in failures {
            print(" - \(failure)")
        }
        return 1
    }

    private static func check(_ condition: Bool, _ message: String) {
        if !condition {
            failures.append(message)
        }
    }

    private static func fixedTemperature(_ value: Double?) -> PowerController.TemperatureSampling {
        return { completion in completion(value) }
    }

    // MARK: - Tests

    private static func testLocalization() {
        check(LocalizationTable.missingKeys().isEmpty, "localization tables differ: \(LocalizationTable.missingKeys())")
        let percentage = L("settings.cpuYellow")
        check(percentage == "黃燈：CPU 忙碌度 (%)" || percentage == "Yellow: CPU usage (%)",
              "settings.cpuYellow did not render percent sign: \(percentage)")
        check(L("menu.quit").isEmpty == false, "menu.quit is empty")
        check(!L("settings.invalid").contains("%"), "settings validation message contains an unresolved format placeholder")
        check(!L("error.ruleValidation").contains("%"), "sudoers validation message contains an unresolved format placeholder")
        check(!L("error.ruleInstall").contains("%"), "sudoers installation message contains an unresolved format placeholder")
    }

    private static func testPowerStateParsing() {
        check(RealPowerBackend.parseSleepDisabled("SleepDisabled 1\n") == true,
              "pmset enabled state parses as true")
        check(RealPowerBackend.parseSleepDisabled("SleepDisabled 0\n") == false,
              "pmset disabled state parses as false")
        check(RealPowerBackend.parseSleepDisabled("SleepDisabledExtra 1\n") == nil,
              "pmset parser must not accept a similarly prefixed field")
        check(RealPowerBackend.parseSleepDisabled("SleepDisabled 1 extra\n") == nil,
              "pmset parser must not accept a malformed value row")
        check(RealPowerBackend.parseSleepDisabled("No SleepDisabled value\n") == nil,
              "missing or malformed pmset state remains unavailable")
    }

    private static func testSettingsValidation() {
        var settings = AppSettings()
        check(settings.isValid, "default settings should be valid")

        settings.yellowCPU = 1
        settings.redCPU = 100
        settings.yellowTemperature = 30
        settings.redTemperature = 110
        settings.consecutiveSamples = 1
        settings.batteryCutoffPercent = 1
        settings.sampleIntervalSeconds = 5
        check(settings.isValid, "inclusive lower and upper setting bounds should be valid")

        settings = AppSettings()
        settings.yellowCPU = 0
        check(!settings.isValid, "CPU threshold below range must be rejected")
        settings = AppSettings()
        settings.redTemperature = 111
        check(!settings.isValid, "temperature threshold above range must be rejected")
        settings = AppSettings()
        settings.yellowCPU = settings.redCPU
        check(settings.validationError == L("settings.invalidRelation"),
              "equal yellow and red thresholds should return a localized relation error")
        settings = AppSettings()
        settings.batteryCutoffPercent = 0
        check(settings.validationError == L("settings.invalidBattery"),
              "battery cutoff below range should return a localized range error")
        settings = AppSettings()
        settings.consecutiveSamples = 11
        check(!settings.isValid, "consecutive sample count above range must be rejected")
        settings = AppSettings()
        settings.autoOffMinutes = 90
        check(!settings.isValid, "unsupported auto-off duration must be rejected")
        settings = AppSettings()
        settings.sampleIntervalSeconds = 601
        check(!settings.isValid, "sample interval above range must be rejected")
    }

    private static func testEscaping() {
        let original = "hello \"world\"\\done\nline"
        let escaped = ScriptEscaping.quoteAppleScriptString(original)
        let expected = "\"hello \\\"world\\\"\\\\done\\nline\""
        check(escaped == expected, "AppleScript escaping incorrect: \(escaped)")

        let shell = ScriptEscaping.quoteShellArgument("/tmp/heat guard's file")
        check(shell == "'/tmp/heat guard'\\''s file'", "shell escaping incorrect: \(shell)")

        let savedRule = SudoersInstaller.rule(username: "tester")
        check(savedRule == "tester ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 1, /usr/bin/pmset -a disablesleep 0",
              "sudoers rule does not allow exactly turn-on and turn-off: \(savedRule ?? "nil")")
        check(SudoersInstaller.rule(username: "bad account") == nil,
              "sudoers generation rejects unsafe account names")
    }

    /// The rule file name, the rule text, and the command PowerBackend runs must
    /// all come from one place. Mismatched names are what let 1.1.0 miss the rule.
    private static func testSudoersRuleNameAndCommand() {
        check(SudoersInstaller.path == "/etc/sudoers.d/heat-guard-off",
              "sudoers install target is not the name on the user's Mac")
        check(SudoersInstaller.allowedCommand == ["/usr/bin/pmset", "-a", "disablesleep", "0"],
              "allowed command is not the automatic turn-off command")
        check(SudoersInstaller.allowedOnCommand == ["/usr/bin/pmset", "-a", "disablesleep", "1"],
              "allowed turn-on command is not the exact pmset invocation")
        if let rule = SudoersInstaller.rule(username: "tester") {
            check(rule.contains("/usr/bin/pmset -a disablesleep 1"),
                  "the rule must allow turn-on so turning on needs no password")
            check(rule.contains(", /usr/bin/pmset -a disablesleep 0"),
                  "the rule must still allow turn-off")
            check(!rule.contains("*"), "the rule must not contain a wildcard")
            check(!rule.contains("NOPASSWD: ALL"), "the rule must not grant every command")
            check(rule.hasSuffix(" " + SudoersInstaller.allowedCommand.joined(separator: " ")),
                  "rule text does not end with the allowed command")
            check(rule.hasPrefix("tester ALL=(root) NOPASSWD: "), "rule text lost the NOPASSWD prefix")
        } else {
            check(false, "rule generation failed for a valid account name")
        }
        if let rule = SudoersInstaller.rule(username: "tester") {
            check(rule.hasSuffix(" " + SudoersInstaller.allowedCommand.joined(separator: " ")),
                  "rule text does not end with the allowed command")
            check(rule.hasPrefix("tester ALL=(root) NOPASSWD: "), "rule text lost the NOPASSWD prefix")
        } else {
            check(false, "rule generation failed for a valid account name")
        }
        if let script = SudoersInstaller.generateInstallScript(username: "tester") {
            check(script.contains("'/etc/sudoers.d/heat-guard-off'"), "install script does not target heat-guard-off")
            check(!script.contains("heatguard-off"), "install script still references the old filename")
        } else {
            check(false, "install script generation failed for a valid account name")
        }
        check(SudoersInstaller.generateInstallScript(username: "bad name;rm") == nil,
              "an invalid account name must not produce an install script")
    }

    /// Rule states: an off-only 1.1.x rule must be offered an upgrade, and a
    /// rule that covers both commands must allow both directions.
    private static func testPasswordlessRuleStates() {
        check(PasswordlessRuleState.none.allowsOff == false, "no rule must not allow passwordless turn-off")
        check(PasswordlessRuleState.none.allowsOn == false, "no rule must not allow passwordless turn-on")
        check(PasswordlessRuleState.none.needsUpgrade == false, "no rule needs installing, not upgrading")
        check(PasswordlessRuleState.offOnly.allowsOff == true, "off-only rule must allow passwordless turn-off")
        check(PasswordlessRuleState.offOnly.allowsOn == false, "off-only rule must not allow passwordless turn-on")
        check(PasswordlessRuleState.offOnly.needsUpgrade == true, "off-only rule must offer the upgrade")
        check(PasswordlessRuleState.onAndOff.allowsOff == true, "on+off rule must allow passwordless turn-off")
        check(PasswordlessRuleState.onAndOff.allowsOn == true, "on+off rule must allow passwordless turn-on")
        check(PasswordlessRuleState.onAndOff.needsUpgrade == false, "on+off rule needs no upgrade")
        check(PasswordlessRuleState.none.labelKey == "settings.rule.status.none"
              && PasswordlessRuleState.offOnly.labelKey == "settings.rule.status.offOnly"
              && PasswordlessRuleState.onAndOff.labelKey == "settings.rule.status.onAndOff",
              "rule state labels must resolve in both languages")
        for state in [PasswordlessRuleState.none, .offOnly, .onAndOff] {
            for language in LocalizationTable.supportedLanguages {
                check(!LocalizationTable.rawValue(state.labelKey, language: language).isEmpty,
                      "missing rule-state label \(state.labelKey) for \(language)")
            }
        }
    }

    /// The capybara walks only while sleep prevention is on, faster as CPU load
    /// rises, and sweats only when the temperature reaches a user threshold.
    private static func testCapybaraModel() {
        check(CapybaraModel.frameInterval(sleepDisabled: false, cpuBusy: 90) == nil,
              "capybara must rest while sleep prevention is off")
        let idle = CapybaraModel.frameInterval(sleepDisabled: true, cpuBusy: 0) ?? -1
        let busy = CapybaraModel.frameInterval(sleepDisabled: true, cpuBusy: 100) ?? -1
        check(abs(idle - CapybaraModel.slowestFrameInterval) < 0.0001,
              "0% CPU must walk at the slowest pace, got \(idle)")
        check(abs(busy - CapybaraModel.fastestFrameInterval) < 0.0001,
              "100% CPU must walk at the fastest pace, got \(busy)")
        let mid = CapybaraModel.frameInterval(sleepDisabled: true, cpuBusy: 50) ?? -1
        check(mid < idle && mid > busy, "pace must fall between the extremes as CPU rises")
        check(CapybaraModel.frameInterval(sleepDisabled: true, cpuBusy: nil)
              == CapybaraModel.slowestFrameInterval,
              "missing CPU data must count as idle")
        check(CapybaraModel.frameInterval(sleepDisabled: true, cpuBusy: 250) == busy,
              "CPU above 100% must clamp to the fastest pace")

        check(CapybaraModel.sweatDrops(temperatureC: nil, yellow: 65, red: 80) == 0,
              "a missing temperature must never show sweat")
        check(CapybaraModel.sweatDrops(temperatureC: 60, yellow: 65, red: 80) == 0,
              "below the yellow line there must be no sweat")
        check(CapybaraModel.sweatDrops(temperatureC: 65, yellow: 65, red: 80) == 1,
              "at the yellow line there must be one drop")
        check(CapybaraModel.sweatDrops(temperatureC: 80, yellow: 65, red: 80) == 2,
              "at the red line there must be two drops")

        check(CapybaraDisplayMode.menuBar.showsMenuBar && !CapybaraDisplayMode.menuBar.showsDesktop,
              "menu-bar mode must show only the menu bar")
        check(!CapybaraDisplayMode.desktop.showsMenuBar && CapybaraDisplayMode.desktop.showsDesktop,
              "desktop mode must show only the widget")
        check(CapybaraDisplayMode.both.showsMenuBar && CapybaraDisplayMode.both.showsDesktop,
              "both mode must show the menu bar and the widget")
        check(CapybaraDisplayMode(rawValue: 9) == nil,
              "an unknown stored display mode must not decode")
        check(CapybaraDisplayMode.allCases.map(\.localizationKey).allSatisfy { !$0.isEmpty },
              "every display mode must have a localization key")
    }

    /// The status-bar glyph must follow the state alone. This is the regression
    /// that made turning ON keep showing the empty cup.
    private static func testStatusIconMapping() {
        let enabled = StatusIcon.appearance(sleepDisabled: true, alertLevel: .normal)
        let disabled = StatusIcon.appearance(sleepDisabled: false, alertLevel: .normal)
        check(enabled.symbolName == StatusIcon.enabledSymbol,
              "sleep prevention on must use the filled cup, got \(enabled.symbolName)")
        check(disabled.symbolName == StatusIcon.disabledSymbol,
              "sleep prevention off must use the empty cup, got \(disabled.symbolName)")
        check(enabled.symbolName != disabled.symbolName, "the two states must not share a symbol")
        check(enabled.badge.isEmpty && disabled.badge.isEmpty, "normal level must show no badge")
        check(StatusIcon.appearance(sleepDisabled: true, alertLevel: .yellow).badge.isEmpty,
              "yellow level must not change the menu-bar item; it is shown in the menu and Settings")
        check(StatusIcon.appearance(sleepDisabled: false, alertLevel: .red).badge == " 🔴",
              "red level must show the red badge")
        check(StatusIcon.appearance(for: PowerStatus(sleepDisabled: true,
                                                    ownsSleepDisabled: true,
                                                    available: true,
                                                    reading: PowerReading(sleepDisabled: true),
                                                    alertLevel: .normal,
                                                    pendingAutoOff: false,
                                                    warning: nil)).symbolName == StatusIcon.enabledSymbol,
              "a whole PowerStatus must map to the filled cup")
    }

    /// User feedback: 「連續次數（每次檢查）」 and 「自訂項目」 did not say what they meant.
    /// Each field must carry a plain label and help text in BOTH languages.
    private static func testSettingsLabelClarity() {
        for language in LocalizationTable.supportedLanguages {
            let samples = LocalizationTable.rawValue("settings.samples", language: language)
            check(samples != "連續次數（每次檢查）" && samples != "Consecutive checks",
                  "settings.samples is still the unclear old label in \(language)")
            check(!samples.isEmpty, "settings.samples must exist in \(language)")
            let samplesHelp = LocalizationTable.rawValue("settings.samples.help", language: language)
            // Two substitutions: the interval, and the interval again so 3 reads
            // as "about 3 × N seconds".
            check(samplesHelp.components(separatedBy: "%@").count == 3,
                  "settings.samples.help must take the interval twice in \(language)")
            check(!samplesHelp.isEmpty && samplesHelp != "settings.samples.help",
                  "settings.samples.help must exist in \(language)")

            let custom = LocalizationTable.rawValue("settings.auto.custom", language: language)
            check(custom.contains("app:Xcode"), "custom help must name app:Xcode in \(language)")
            check(custom.contains("python"), "custom help must name a plain process in \(language)")
            // Chinese says 「逗號分隔」 rather than printing an ASCII comma, so the
            // separator must be recognisable in either writing system.
            let mentionsComma = custom.contains(",") || custom.contains("，")
                || custom.contains("逗號") || custom.lowercased().contains("comma")
            check(mentionsComma, "custom help must mention comma separation in \(language)")
            let label = LocalizationTable.rawValue("settings.auto.customLabel", language: language)
            check(label != "自訂項目" && label != "Custom items",
                  "settings.auto.customLabel is still the unclear old label in \(language)")

        }
    }

    /// An enable completion must leave the controller in the state that maps to
    /// the filled cup, and must not be reverted by a read that was still in
    /// flight when the enable finished.
    private static func testEnableRefreshesStatusIcon() {
        let temporaryStoreDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HeatGuardSelftest-\(UUID().uuidString)")
        let store = OwnershipStore(fileURL: temporaryStoreDirectory.appendingPathComponent("state.json"))
        // FakePowerBackend answers every read immediately. ScriptedPowerBackend
        // deliberately holds reads open, so bootstrap with it never completes.
        let backend = FakePowerBackend(reading: PowerReading(sleepDisabled: false))
        let controller = PowerController(backend: backend, store: store, cpuSampler: FixedCPUSampler(10),
                                         temperatureSampler: fixedTemperature(40))
        let bootstrap = waitFor { completion in controller.bootstrap(completion: completion) }
        check(bootstrap == .sleepDisabled, "scripted backend should bootstrap as off")
        let enable = waitFor { completion in controller.enableSleep(completion: completion) }
        check(enable == .succeeded, "scripted enable should succeed")
        let symbol = StatusIcon.appearance(for: controller.status()).symbolName
        check(symbol == StatusIcon.enabledSymbol,
              "an enable completion must map to the filled cup, got \(symbol)")
        check(controller.ownsSleepDisabled, "controller should own sleep after enable")
        try? FileManager.default.removeItem(at: temporaryStoreDirectory)
    }

    /// Race found while investigating 「turning ON does not switch back to the
    /// full cup」: `pmset -g` read that was already running when the enable
    /// finished carried the pre-enable value and flopped the cup back.
    /// With sleep prevention off (the capybara's closed state), CPU and temperature must still be
    /// read and reported, or the fever and heat pictures never appear.
    private static func testClosedStateKeepsCPUAndTemperature() {
        let temporaryStoreDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HeatGuardSelftest-\(UUID().uuidString)")
        let store = OwnershipStore(fileURL: temporaryStoreDirectory.appendingPathComponent("state.json"))
        let backend = ScriptedPowerBackend(reading: PowerReading(sleepDisabled: false))
        let controller = PowerController(backend: backend, store: store, cpuSampler: FixedCPUSampler(88),
                                         temperatureSampler: fixedTemperature(81))
        _ = waitFor { completion in controller.bootstrap(completion: completion) }
        waitFor { completion in controller.sampleNow { _ in completion(()) } }
        let state = controller.status()
        check(state.reading.sleepDisabled == false, "closed state should be read as sleep prevention off")
        check(state.cpuBusy == 88, "closed state must still report CPU use, got \(String(describing: state.cpuBusy))")
        check(state.temperatureC == 81, "closed state must still report temperature, got \(String(describing: state.temperatureC))")
        try? FileManager.default.removeItem(at: temporaryStoreDirectory)
    }

    private static func testInFlightSampleCannotUndoEnable() {
        let temporaryStoreDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HeatGuardSelftest-\(UUID().uuidString)")
        let store = OwnershipStore(fileURL: temporaryStoreDirectory.appendingPathComponent("state.json"))
        let backend = ScriptedPowerBackend(reading: PowerReading(sleepDisabled: false))
        let controller = PowerController(backend: backend, store: store, cpuSampler: FixedCPUSampler(10),
                                         temperatureSampler: fixedTemperature(40))
        // Bootstrap must answer first: with held reads it would never complete.
        backend.holdsReads = false
        _ = waitFor { completion in controller.bootstrap(completion: completion) }
        // A sample that is read at the top but delivered while the enable runs.
        // Only now are reads held open, so exactly one is in flight.
        backend.holdsReads = true
        controller.sampleNow()
        let enable = waitFor { completion in controller.enableSleep(completion: completion) }
        check(enable == .succeeded, "scripted enable should succeed while a sample is open")
        let stale = backend.releasePendingReads()
        // One sample read plus the post-enable pmset verification read, both still open.
        check(stale == 2, "the in-flight sample and the enable verification should still be running, released \(stale)")
        check(controller.status().reading.sleepDisabled == true,
              "an in-flight sample must not undo a completed enable")
        check(StatusIcon.appearance(for: controller.status()).symbolName == StatusIcon.enabledSymbol,
              "the status icon must stay on the filled cup after the stale sample lands")
        // A later read is authoritative again: an external `pmset` wins.
        backend.holdsReads = false
        backend.reading.sleepDisabled = false
        waitFor { completion in controller.sampleNow { _ in completion(()) } }
        check(controller.status().reading.sleepDisabled == false,
              "an external pmset change must still be picked up on the next sample")
        try? FileManager.default.removeItem(at: temporaryStoreDirectory)
    }

    /// A backend that can hold power reads open so a read still in flight when a
    /// local change completes can be delivered afterwards, exactly as it happens
    /// when `pmset -g` is slow.
    ///
    /// Holding is off by default: bootstrap and other reads that are expected
    /// to answer still complete immediately. A test that wants an in-flight
    /// read turns it on around the single read it cares about.
    private final class ScriptedPowerBackend: PowerBackend {
        private let lock = NSLock()
        private var reads: [(PowerReading?, (PowerReading?) -> Void)] = []
        public var reading: PowerReading
        public var setCalls: [(enabled: Bool, allowPrompt: Bool)] = []
        /// When true, `readPowerState` keeps the read open until
        /// `releasePendingReads()` is called.
        public var holdsReads = false
        /// When true, every read reports failure (`pmset -g` unavailable).
        public var failsReads = false

        init(reading: PowerReading) { self.reading = reading }

        public func readPowerState(completion: @escaping (PowerReading?) -> Void) {
            lock.lock()
            if failsReads {
                lock.unlock()
                completion(nil)
                return
            }
            // Snapshot at call time, before any pending local change.
            let snapshot = reading
            if holdsReads {
                reads.append((snapshot, completion))
                lock.unlock()
                return
            }
            lock.unlock()
            completion(snapshot)
        }

        public func setSleepDisabled(_ enabled: Bool,
                                     allowPrompt: Bool,
                                     completion: @escaping (SetResult) -> Void) {
            lock.lock()
            setCalls.append((enabled: enabled, allowPrompt: allowPrompt))
            reading.sleepDisabled = enabled
            lock.unlock()
            completion(.succeeded)
        }

        /// Delivers every held read and returns how many were pending.
        public func releasePendingReads() -> Int {
            lock.lock()
            let pending = reads
            reads.removeAll()
            lock.unlock()
            for (value, completion) in pending { completion(value) }
            return pending.count
        }
    }

    /// Passwordless-rule decisions: the warning before a manual turn-on, the retry gate
    /// after a failed automatic turn-off, and the persistent menu notice.
    /// The in-app replacement must swap the folder in place and leave no backup behind.
    private static func testUpdateReplacement() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("hg-replace-test-\(UUID().uuidString)")
        let current = root.appendingPathComponent("Apps/HeatGuard.app")
        let next = root.appendingPathComponent("Staging/HeatGuard.app")
        let fm = FileManager.default
        try? fm.createDirectory(at: current, withIntermediateDirectories: true)
        try? fm.createDirectory(at: next, withIntermediateDirectories: true)
        try? "old".write(to: current.appendingPathComponent("marker.txt"), atomically: true, encoding: .utf8)
        try? "new".write(to: next.appendingPathComponent("marker.txt"), atomically: true, encoding: .utf8)
        do {
            try UpdateInstaller.replace(with: next, current: current)
            let text = try? String(contentsOf: current.appendingPathComponent("marker.txt"), encoding: .utf8)
            check(text == "new", "replacement must put the new app in place")
            let leftovers = (try? fm.contentsOfDirectory(atPath: root.appendingPathComponent("Apps").path)) ?? []
            check(leftovers == ["HeatGuard.app"], "replacement must leave no backup or staged copy behind")
        } catch {
            check(false, "replacement of a writable folder failed: \(error)")
        }
        try? fm.removeItem(at: root)
    }

    private static func testSafetyRulePolicy() {
        // Warn before turning on unless the rule allows passwordless turn-off.
        check(SafetyRulePolicy.needsManualEnableWarning(ruleState: nil), "an unchecked rule must be treated as missing")
        check(SafetyRulePolicy.needsManualEnableWarning(ruleState: PasswordlessRuleState.none), "no rule must warn")
        check(!SafetyRulePolicy.needsManualEnableWarning(ruleState: .offOnly), "turn-off-only rule allows cutoffs, no warning")
        check(!SafetyRulePolicy.needsManualEnableWarning(ruleState: .onAndOff), "complete rule must not warn")

        // Failure without permission: no further automatic attempts.
        check(SafetyRulePolicy.mayRetryAutoOff(pendingFailure: false, offAllowed: false), "no failure means no block")
        check(!SafetyRulePolicy.mayRetryAutoOff(pendingFailure: true, offAllowed: false),
              "a failed automatic turn-off must not be retried without the rule")
        // Permission granted afterwards: the next sample may retry.
        check(SafetyRulePolicy.mayRetryAutoOff(pendingFailure: true, offAllowed: true),
              "after the rule allows turn-off, the next sample must retry")

        // Persistent menu notice while sleep is held.
        check(SafetyRulePolicy.showsCutoffsDisabledNotice(sleepPrevented: true, ruleState: PasswordlessRuleState.none),
              "held sleep without the rule must show the notice")
        check(SafetyRulePolicy.showsCutoffsDisabledNotice(sleepPrevented: true, ruleState: nil),
              "held sleep with an unchecked rule must show the notice")
        check(!SafetyRulePolicy.showsCutoffsDisabledNotice(sleepPrevented: true, ruleState: .onAndOff),
              "complete rule must hide the notice")
        check(!SafetyRulePolicy.showsCutoffsDisabledNotice(sleepPrevented: false, ruleState: PasswordlessRuleState.none),
              "no notice when sleep is not held")
    }

    private static func testMenuUpdatePolicy() {
        let keysA = ["action:none", "separator", "action:toggleSleep:"]
        let keysB = ["action:none", "action:toggleSleep:"]
        check(MenuUpdatePolicy.decide(menuIsOpen: false, currentKeys: keysA, newKeys: keysB) == .replaceItems,
              "closed menu must be rebuilt structurally")
        check(MenuUpdatePolicy.decide(menuIsOpen: false, currentKeys: keysA, newKeys: keysA) == .replaceItems,
              "closed menu must be rebuilt even when the shape is unchanged")
        check(MenuUpdatePolicy.decide(menuIsOpen: true, currentKeys: keysA, newKeys: keysA) == .updateInPlace,
              "open menu with the same shape must only update text in place")
        check(MenuUpdatePolicy.decide(menuIsOpen: true, currentKeys: keysA, newKeys: keysB) == .deferUntilClosed,
              "open menu must never insert or remove items (1.1.0 crash)")
        check(MenuUpdatePolicy.key(isSeparator: true, action: nil, submenuItemCount: nil) == "separator",
              "separator key changed")
        check(MenuUpdatePolicy.key(isSeparator: false, action: "openSettings", submenuItemCount: nil)
              != MenuUpdatePolicy.key(isSeparator: false, action: "openSettings", submenuItemCount: 3),
              "a submenu must count as a different shape")
    }

    private static func testSudoersGeneration() {
        guard let script = SudoersInstaller.generateInstallScript(username: "tester") else {
            check(false, "could not generate install script")
            return
        }
        check(script.contains("/usr/bin/mktemp /etc/sudoers.d/.heatguard.XXXXXX"), "install script must create its temp file as root in sudoers.d")
        check(script.contains("umask 077"), "install script lacks umask 077")
        check(script.contains("/bin/chmod 0440") && script.contains("/usr/sbin/chown root:wheel"), "install script lacks root ownership and mode")
        check(script.contains("/bin/mv -f"), "install script must move the checked file into place")
        check(script.contains("NOPASSWD: /usr/bin/pmset -a disablesleep 1, /usr/bin/pmset -a disablesleep 0"),
              "install script does not embed the full rule text")
        check(!script.contains("/tmp") && !script.contains("heatguard-sudoers"),
              "install script must not reference any user-writable temporary path")
        check(script.contains("'/etc/sudoers.d/heat-guard-off'"), "install script lacks target path")
        check(script.contains("with administrator privileges"), "install script lacks administrator privileges")
        check(script.contains("/usr/sbin/visudo -cf") && script.contains("/bin/mv -f")
              && script.contains("/usr/bin/grep -q 'NOPASSWD: /usr/bin/pmset -a disablesleep'"),
              "install script must validate and only replace a HeatGuard rule")
    }

    private static func testCPULoadNeedsNoTemperature() {
        var counters = SampleCounters()
        let settings = AppSettings()
        for _ in 1...10 {
            let decision = SafetyPolicy.evaluate(input: CutoffInput(cpuBusy: 99, temperatureC: 50, thermal: .nominal,
                                                                    batteryPercent: 100, onAC: true),
                                                 settings: settings, counters: &counters)
            check(!decision.shouldAutoOff, "high CPU load with a normal temperature must not cut off")
        }
        let oneMissed = SafetyPolicy.evaluate(input: CutoffInput(cpuBusy: 99, temperatureC: nil, thermal: .nominal,
                                                                 batteryPercent: 100, onAC: true),
                                              settings: settings, counters: &counters)
        check(!oneMissed.shouldAutoOff, "one missed temperature reading must not cut off at once")
    }

    private static func testIdleDetection() {
        var tracker = IdleTracker()
        let start = Date(timeIntervalSince1970: 1_000_000)
        func at(_ minutes: Double, _ cpu: Double?, watching: Bool = true) -> Bool {
            tracker.update(watching: watching, cpuPercent: cpu, now: start.addingTimeInterval(minutes * 60))
        }
        check(!at(0, 0) && !at(29, 1), "idle shorter than the limit must not ask")
        check(at(30, 1), "a full idle stretch must ask")
        check(!at(90, 1), "the same idle stretch must ask only once")
        check(!at(91, 80) && !at(92, 1) && at(122, 1), "busy again, then idle again, asks again")
        check(!at(123, nil) && !at(160, 1), "an unknown reading restarts the stretch")
        check(!at(161, 1, watching: false) && !at(200, 1), "nothing watched restarts the stretch")

        let ps = [
            "  100     1   0.5 /usr/local/bin/claude",
            "  101   100  40.0 /bin/zsh -c make",
            "  102   101  50.0 swiftc -O main.swift",
            "  200     1   2.0 /Applications/Cursor.app/Contents/MacOS/Cursor",
            "  201   200   1.0 Cursor Helper",
            "  300     1  90.0 /usr/bin/unrelated",
        ].joined(separator: "\n")
        let found = AutoTriggerPolicy.watchedProcesses(psOutput: ps, names: ["claude"], appPIDs: [200])
        check(found.matches == ["claude"], "the command-line tool must still be matched")
        check(abs(found.cpuPercent - 93.5) < 0.01,
              "CPU must include child processes and leave out unrelated ones, got \(found.cpuPercent)")
    }

    private static func testSafetyPolicy() {
        var counters = SampleCounters()
        var settings = AppSettings()
        settings.consecutiveSamples = 3

        let first = SafetyPolicy.evaluate(input: CutoffInput(cpuBusy: 99,
                                                              temperatureC: nil,
                                                              thermal: .nominal,
                                                              batteryPercent: 100,
                                                              onAC: true),
                                          settings: settings,
                                          counters: &counters)
        check(first.shouldAutoOff == false, "first red CPU sample should not immediately cut off")

        let second = SafetyPolicy.evaluate(input: CutoffInput(cpuBusy: 99,
                                                               temperatureC: nil,
                                                               thermal: .nominal,
                                                               batteryPercent: 100,
                                                               onAC: true),
                                           settings: settings,
                                           counters: &counters)
        check(second.shouldAutoOff == false, "second red CPU sample should not immediately cut off")

        let third = SafetyPolicy.evaluate(input: CutoffInput(cpuBusy: 99,
                                                             temperatureC: nil,
                                                             thermal: .nominal,
                                                             batteryPercent: 100,
                                                             onAC: true),
                                          settings: settings,
                                          counters: &counters)
        check(third.shouldAutoOff && third.reason == .cpu, "third consecutive red CPU sample should cut off")

        counters.reset()
        let hotFirst = SafetyPolicy.evaluate(input: CutoffInput(cpuBusy: 10,
                                                                temperatureC: 90,
                                                                thermal: .nominal,
                                                                batteryPercent: 100,
                                                                onAC: true),
                                              settings: settings,
                                              counters: &counters)
        let hotSecond = SafetyPolicy.evaluate(input: CutoffInput(cpuBusy: 10,
                                                                 temperatureC: 90,
                                                                 thermal: .nominal,
                                                                 batteryPercent: 100,
                                                                 onAC: true),
                                               settings: settings,
                                               counters: &counters)
        let hotThird = SafetyPolicy.evaluate(input: CutoffInput(cpuBusy: 10,
                                                                temperatureC: 90,
                                                                thermal: .nominal,
                                                                batteryPercent: 100,
                                                                onAC: true),
                                              settings: settings,
                                              counters: &counters)
        check(!hotFirst.shouldAutoOff && !hotSecond.shouldAutoOff
              && hotThird.shouldAutoOff && hotThird.reason == .temperature,
              "temperature cutoff requires configured consecutive samples")

        counters.reset()
        for _ in 1...10 {
            let decision = SafetyPolicy.evaluate(input: CutoffInput(cpuBusy: 10,
                                                                   temperatureC: nil,
                                                                   thermal: .nominal,
                                                                   batteryPercent: nil,
                                                                   onAC: true),
                                                 settings: settings,
                                                 counters: &counters)
            check(decision.shouldAutoOff == false, "unavailable temperature must not force an auto-off as a zero reading")
        }

        counters.reset()
        let battery = SafetyPolicy.evaluate(input: CutoffInput(cpuBusy: 10,
                                                               temperatureC: 40,
                                                               thermal: .nominal,
                                                               batteryPercent: 20,
                                                               onAC: false),
                                            settings: settings,
                                            counters: &counters)
        check(battery.shouldAutoOff && battery.reason == .battery, "battery at cutoff on battery power must cut off")

        counters.reset()
        let batteryAboveCutoff = SafetyPolicy.evaluate(input: CutoffInput(cpuBusy: 10,
                                                                          temperatureC: 40,
                                                                          thermal: .nominal,
                                                                          batteryPercent: 21,
                                                                          onAC: false),
                                                       settings: settings,
                                                       counters: &counters)
        check(!batteryAboveCutoff.shouldAutoOff, "battery above the cutoff must not auto-off")

        counters.reset()
        let batteryOnAC = SafetyPolicy.evaluate(input: CutoffInput(cpuBusy: 10,
                                                                   temperatureC: 40,
                                                                   thermal: .nominal,
                                                                   batteryPercent: 1,
                                                                   onAC: true),
                                                settings: settings,
                                                counters: &counters)
        check(!batteryOnAC.shouldAutoOff, "low battery percentage while on AC must not auto-off")

        var batteryDisabledSettings = settings
        batteryDisabledSettings.batteryCutoffEnabled = false
        counters.reset()
        let batteryCutoffDisabled = SafetyPolicy.evaluate(input: CutoffInput(cpuBusy: 10,
                                                                             temperatureC: 40,
                                                                             thermal: .nominal,
                                                                             batteryPercent: 1,
                                                                             onAC: false),
                                                          settings: batteryDisabledSettings,
                                                          counters: &counters)
        check(!batteryCutoffDisabled.shouldAutoOff, "disabled battery cutoff must not auto-off")

        var unplugSettings = AppSettings()
        unplugSettings.consecutiveSamples = 3
        unplugSettings.turnOffWhenUnplugged = true
        unplugSettings.batteryCutoffEnabled = false
        let unplugged = SafetyPolicy.evaluate(input: CutoffInput(cpuBusy: 10,
                                                                temperatureC: 40,
                                                                thermal: .nominal,
                                                                batteryPercent: 99,
                                                                onAC: false),
                                              settings: unplugSettings,
                                              counters: &counters)
        check(unplugged.shouldAutoOff && unplugged.reason == .unplugged, "unplugged option must cut off without AC")

        var timerSettings = AppSettings()
        timerSettings.consecutiveSamples = 3
        timerSettings.autoOffMinutes = 120
        let timer = SafetyPolicy.evaluate(input: CutoffInput(cpuBusy: 10,
                                                             temperatureC: 40,
                                                             thermal: .nominal,
                                                             batteryPercent: 100,
                                                             onAC: true,
                                                             now: Date(timeIntervalSince1970: 10_000),
                                                             enabledAt: Date(timeIntervalSince1970: 2_000)),
                                           settings: timerSettings,
                                           counters: &counters)
        let remaining = SafetyPolicy.remainingSeconds(now: Date(timeIntervalSince1970: 10_000),
                                                     enabledAt: Date(timeIntervalSince1970: 3_940),
                                                     settings: timerSettings)
        counters.reset()
        let timerNotElapsed = SafetyPolicy.evaluate(input: CutoffInput(cpuBusy: 10,
                                                                       temperatureC: 40,
                                                                       thermal: .nominal,
                                                                       batteryPercent: 100,
                                                                       onAC: true,
                                                                       now: Date(timeIntervalSince1970: 9_199),
                                                                       enabledAt: Date(timeIntervalSince1970: 2_000)),
                                                    settings: timerSettings,
                                                    counters: &counters)
        check(timer.shouldAutoOff && timer.reason == .timer, "expired auto-off timer must cut off")
        check(!timerNotElapsed.shouldAutoOff, "auto-off timer must not trigger before its deadline")
        check(remaining == 1_140, "auto-off remaining time should be 1140 seconds, got \(remaining ?? -1)")

        counters.reset()
        let thermal = SafetyPolicy.evaluate(input: CutoffInput(cpuBusy: 10,
                                                               temperatureC: 40,
                                                               thermal: .serious,
                                                               batteryPercent: 100,
                                                               onAC: true),
                                            settings: settings,
                                            counters: &counters)
        check(thermal.shouldAutoOff && thermal.reason == .thermal, "serious thermal state must cut off")
    }

    private static func testOwnershipStartTimeValidation() {
        let store = OwnershipStore(fileURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("HeatGuardStartTime-\(UUID().uuidString)/state.json"))
        let record = store.currentRecord()
        check(record.processStartTime > 0, "current process start time should be available")
        check(store.isCurrentProcess(record), "current process should match its exact ownership marker")

        let reusedPID = OwnershipRecord(pid: record.pid,
                                        processStartTime: record.processStartTime + 0.5,
                                        enabledAt: record.enabledAt)
        check(!store.isCurrentProcess(reusedPID), "PID reuse within one second must not match current ownership")
        check(store.isStale(reusedPID), "a different start time for a live PID must be stale")
    }

    private static func testOwnershipAndRestore() {
        let temporaryStoreDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HeatGuardSelftest-\(UUID().uuidString)")
        let store = OwnershipStore(fileURL: temporaryStoreDirectory.appendingPathComponent("state.json"))
        let backend = FakePowerBackend(reading: PowerReading(sleepDisabled: false))
        let controller = PowerController(backend: backend,
                                         store: store,
                                         cpuSampler: FixedCPUSampler(10),
                                         temperatureSampler: fixedTemperature(40))

        let bootstrap = waitFor { completion in controller.bootstrap(completion: completion) }
        check(bootstrap == .sleepDisabled, "disabled fake state should bootstrap without ownership")
        let enableResult = waitFor { completion in controller.enableSleep(completion: completion) }
        check(enableResult == .succeeded, "fake backend enable should succeed")
        check(backend.setCalls.contains(where: { $0.enabled }) == true, "enable was not sent to the backend")
        check(store.load() != nil, "ownership marker was not written after enabling")
        check(controller.ownsSleepDisabled == true, "controller should own sleep after enabling")

        let restoreResult = waitFor { completion in controller.restoreIfOwned(completion: completion) }
        check(restoreResult == .succeeded, "restore should succeed")
        check(backend.setCalls.contains(where: { $0.enabled == false }) == true, "restore did not send disable")
        check(store.load() == nil, "ownership marker was not cleared after restore")
        check(controller.ownsSleepDisabled == false, "controller should not own sleep after restore")

        try? FileManager.default.removeItem(at: temporaryStoreDirectory)
    }

    /// 「延長 1 小時」 must postpone the auto-off deadline by 60 minutes, and the new
    /// start time must be written to the ownership record.
    private static func testAutoOffExtensionAddsOneHour() {
        let temporaryStoreDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HeatGuardSelftest-\(UUID().uuidString)")
        let store = OwnershipStore(fileURL: temporaryStoreDirectory.appendingPathComponent("state.json"))
        let backend = FakePowerBackend(reading: PowerReading(sleepDisabled: false))
        let controller = PowerController(backend: backend,
                                         store: store,
                                         cpuSampler: FixedCPUSampler(10),
                                         temperatureSampler: fixedTemperature(40))
        _ = waitFor { completion in controller.bootstrap(completion: completion) }
        _ = waitFor { completion in controller.enableSleep(completion: completion) }

        setAutoOff(minutes: 120)
        controller.automationAllowed = true
        if let before = controller.autoOffRemainingSeconds(), let recordBefore = store.load() {
            check(controller.extendAutoOff(minutes: 60), "extending the auto-off timer by one hour should succeed")
            let after = controller.autoOffRemainingSeconds() ?? -1
            check(abs((after - before) - 3600) <= 5,
                  "extension must add about 3600 s to the remaining auto-off time, got \(after - before)")
            if let recordAfter = store.load() {
                let shift = recordAfter.enabledAt.timeIntervalSince(recordBefore.enabledAt)
                check(abs(shift - 3600) <= 1,
                      "the extension must be saved in the ownership record, saved shift \(shift)")
            } else {
                check(false, "the ownership record must still exist after extending")
            }
        } else {
            check(false, "auto-off timer should report remaining time after enabling")
        }
        try? FileManager.default.removeItem(at: temporaryStoreDirectory)
    }

    private static func testAutomaticOffDoesNotPrompt() {
        let temporaryStoreDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HeatGuardSelftest-\(UUID().uuidString)")
        let store = OwnershipStore(fileURL: temporaryStoreDirectory.appendingPathComponent("state.json"))
        let backend = FakePowerBackend(reading: PowerReading(sleepDisabled: false))
        let controller = PowerController(backend: backend,
                                         store: store,
                                         cpuSampler: FixedCPUSampler(10),
                                         temperatureSampler: fixedTemperature(40))
        _ = waitFor { completion in controller.bootstrap(completion: completion) }
        _ = waitFor { completion in controller.enableSleep(completion: completion) }
        backend.setResult = .failed("simulated missing passwordless rule")
        let result = waitFor { completion in controller.disableSleep(manual: false, completion: completion) }
        let lastCall = backend.setCalls.last
        check(result == .failed("simulated missing passwordless rule"), "simulated automatic restore failure is surfaced")
        check(lastCall?.allowPrompt == false, "automatic restore must not open an administrator prompt")
        check(controller.hasPendingAutoOff && store.load() != nil,
              "failed automatic restore retains ownership and waits for the user")
        try? FileManager.default.removeItem(at: temporaryStoreDirectory)
    }

    /// After one failed automatic turn-off, later cutoff samples must not keep retrying
    /// (each retry would fail the same way without a password). The warning must say what to do.
    private static func testFailedAutomaticOffIsNotRetriedEverySample() {
        let temporaryStoreDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HeatGuardSelftest-\(UUID().uuidString)")
        let store = OwnershipStore(fileURL: temporaryStoreDirectory.appendingPathComponent("state.json"))
        let backend = FakePowerBackend(reading: PowerReading(sleepDisabled: false))
        // 100% CPU with no temperature reading: the consecutive-sample rule triggers a cutoff.
        let controller = PowerController(backend: backend,
                                         store: store,
                                         cpuSampler: FixedCPUSampler(100),
                                         temperatureSampler: fixedTemperature(nil))
        _ = waitFor { completion in controller.bootstrap(completion: completion) }
        _ = waitFor { completion in controller.enableSleep(completion: completion) }
        backend.setResult = .failed("simulated missing passwordless rule")
        for _ in 0..<6 {
            let _: CutoffDecision? = waitFor { completion in controller.sampleNow { completion($0) } }
        }
        let automaticOffs = backend.setCalls.filter { !$0.enabled }.count
        check(automaticOffs == 1,
              "a failed automatic turn-off must not be retried by later samples, got \(automaticOffs) attempts")
        check(controller.hasPendingAutoOff && controller.ownsSleepDisabled,
              "after a failed automatic turn-off HeatGuard keeps ownership and waits for the user")
        check(controller.lastWarning?.hasSuffix(L("warning.restoreNeeded")) == true,
              "the failed automatic turn-off warning must tell the user how to restore sleep")
        try? FileManager.default.removeItem(at: temporaryStoreDirectory)
    }

    /// Update-check parsing, ordering and the once-a-day gate. No network is used.
    private static func testUpdateCheckerRules() {
        check(UpdateChecker.isNewer("v1.1.3", than: "1.1.2"), "1.1.3 must be newer than 1.1.2")
        check(UpdateChecker.isNewer("1.10.0", than: "1.9.9"), "versions compare numerically, not as text")
        check(!UpdateChecker.isNewer("1.1.2", than: "1.1.2"), "the same version is not newer")
        check(!UpdateChecker.isNewer("1.1.2", than: "1.1.3"), "an older tag is not newer")
        check(!UpdateChecker.isNewer("1.1", than: "1.1.0") && !UpdateChecker.isNewer("1.1.0", than: "1.1"),
              "missing components count as zero")
        check(!UpdateChecker.isNewer("1.2.0-beta", than: "1.1.2"), "pre-release suffixes are not compared")
        check(!UpdateChecker.isNewer("latest", than: "1.1.2"), "a non-version tag is never newer")

        let release = "https://github.com/IaMuSC/HeatGuard/releases/tag/v1.1.3"
        let newer = Data("{\"tag_name\":\"v1.1.3\",\"html_url\":\"\(release)\"}".utf8)
        let current = Data("{\"tag_name\":\"v1.1.2\",\"html_url\":\"\(release)\"}".utf8)
        let foreign = Data("{\"tag_name\":\"v9.9.9\",\"html_url\":\"https://example.com/evil\"}".utf8)
        check(UpdateChecker.outcome(fromJSON: newer, currentVersion: "1.1.2")
              == .updateAvailable(version: "1.1.3", pageURL: URL(string: release)!, zipURL: nil, sumsURL: nil),
              "a newer release must report its version and release page")
        let withAssets = Data("""
        {"tag_name":"v1.1.4","html_url":"https://github.com/IaMuSC/HeatGuard/releases/tag/v1.1.4",
         "assets":[{"name":"HeatGuard-1.1.4.zip","browser_download_url":"https://github.com/IaMuSC/HeatGuard/releases/download/v1.1.4/HeatGuard-1.1.4.zip"},
                   {"name":"SHA256SUMS.txt","browser_download_url":"https://github.com/IaMuSC/HeatGuard/releases/download/v1.1.4/SHA256SUMS.txt"}]}
        """.utf8)
        if case let .updateAvailable(_, _, zip, sums) = UpdateChecker.outcome(fromJSON: withAssets, currentVersion: "1.1.3") {
            check(zip?.lastPathComponent == "HeatGuard-1.1.4.zip" && sums?.lastPathComponent == "SHA256SUMS.txt",
                  "matching assets must be found by name")
        } else {
            check(false, "a release with assets must still report an update")
        }
        let foreignAssets = Data("""
        {"tag_name":"v1.1.4","html_url":"https://github.com/IaMuSC/HeatGuard/releases/tag/v1.1.4",
         "assets":[{"name":"HeatGuard-1.1.4.zip","browser_download_url":"https://example.com/HeatGuard-1.1.4.zip"}]}
        """.utf8)
        if case let .updateAvailable(_, _, zip, sums) = UpdateChecker.outcome(fromJSON: foreignAssets, currentVersion: "1.1.3") {
            check(zip == nil && sums == nil, "assets outside this repository's downloads must be refused")
        }
        check(UpdateInstaller.expectedSHA256(sums: "ABCDEF  HeatGuard-1.1.4.zip\nBBB *other.zip\n",
                                             fileName: "HeatGuard-1.1.4.zip") == "abcdef",
              "the expected hash must be read by file name, lowercased")
        check(UpdateInstaller.expectedSHA256(sums: "BBB  other.zip\n", fileName: "HeatGuard-1.1.4.zip") == nil,
              "a missing file name must not yield a hash")
        check(UpdateChecker.outcome(fromJSON: current, currentVersion: "1.1.2") == .upToDate,
              "the same release must report up to date")
        check(UpdateChecker.outcome(fromJSON: foreign, currentVersion: "1.1.2") == .unavailable,
              "a release page outside this repository must never be opened")
        check(UpdateChecker.outcome(fromJSON: Data("<html>Not Found</html>".utf8), currentVersion: "1.1.2") == .unavailable,
              "a non-JSON reply (for example 404) must be quietly unavailable")

        let now = Date()
        check(UpdateChecker.isDue(now: now, lastCheck: nil), "the first automatic check must run")
        check(!UpdateChecker.isDue(now: now, lastCheck: now.addingTimeInterval(-3600)),
              "a check an hour ago must not repeat")
        check(UpdateChecker.isDue(now: now, lastCheck: now.addingTimeInterval(-25 * 3600)),
              "a check more than a day ago must run again")
        check(AppSettings().autoUpdateCheckEnabled, "automatic update checks are on by default")
    }

    /// The 公益 link is fixed, https, and points at the organization's own site.
    private static func testCharityLink() {
        check(CharityLink.url.absoluteString == "https://www.homelesstaiwan.org/", "charity link must be the 芒草心 site")
        for language in LocalizationTable.supportedLanguages {
            check(!LocalizationTable.rawValue("menu.charity", language: language).isEmpty
                  && LocalizationTable.rawValue("menu.charity", language: language) != "menu.charity",
                  "menu.charity must be localized in \(language)")
        }
    }

    private static func testAllRestoreTriggers() {
        for trigger in RestoreTrigger.allCases {
            let temporaryStoreDirectory = FileManager.default.temporaryDirectory
                .appendingPathComponent("HeatGuardSelftest-\(UUID().uuidString)")
            let store = OwnershipStore(fileURL: temporaryStoreDirectory.appendingPathComponent("state.json"))
            let backend = FakePowerBackend(reading: PowerReading(sleepDisabled: false))
            let controller = PowerController(backend: backend,
                                             store: store,
                                             cpuSampler: FixedCPUSampler(10),
                                             temperatureSampler: fixedTemperature(40))
            _ = waitFor { completion in controller.bootstrap(completion: completion) }
            _ = waitFor { completion in controller.enableSleep(completion: completion) }
            let result = waitFor { completion in
                controller.restoreIfOwned(for: trigger, completion: completion)
            }
            check(result == .succeeded && backend.reading.sleepDisabled == false && store.load() == nil,
                  "restore path should clear HeatGuard-owned state for \(trigger)")
            try? FileManager.default.removeItem(at: temporaryStoreDirectory)
        }
    }

    private static func testNeverDisableForeignState() {
        let temporaryStoreDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HeatGuardSelftest-\(UUID().uuidString)")
        let store = OwnershipStore(fileURL: temporaryStoreDirectory.appendingPathComponent("state.json"))
        let backend = FakePowerBackend(reading: PowerReading(sleepDisabled: true))
        let controller = PowerController(backend: backend,
                                         store: store,
                                         cpuSampler: FixedCPUSampler(99),
                                         temperatureSampler: fixedTemperature(90))

        let bootstrap = waitFor { completion in controller.bootstrap(completion: completion) }
        check(bootstrap == .enabledBySomethingElse, "missing marker should mean enabled by something else")
        let enable = waitFor { completion in controller.enableSleep(completion: completion) }
        check(enable != .succeeded, "HeatGuard must not claim a state it did not enable")
        waitFor { completion in controller.sampleNow { _ in completion(()) } }
        check(backend.setCalls.isEmpty, "automatic safety cutoffs attempted to change a foreign sleep state")

        let manual = waitFor { completion in controller.disableSleep(manual: true, completion: completion) }
        check(manual == .succeeded, "manual turn-off of foreign state should be allowed")
        check(backend.setCalls.contains(where: { $0.enabled == false }) == true, "manual foreign turn-off was not sent")

        try? FileManager.default.removeItem(at: temporaryStoreDirectory)
    }

    private static func testStaleMarkerOptions() {
        let temporaryStoreDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HeatGuardSelftest-\(UUID().uuidString)")
        let store = OwnershipStore(fileURL: temporaryStoreDirectory.appendingPathComponent("state.json"))
        let backend = FakePowerBackend(reading: PowerReading(sleepDisabled: true))
        let controller = PowerController(backend: backend,
                                         store: store,
                                         cpuSampler: FixedCPUSampler(10),
                                         temperatureSampler: fixedTemperature(40))
        let staleRecord = OwnershipRecord(pid: Int32.max, processStartTime: 1, enabledAt: Date(timeIntervalSince1970: 10))
        try? store.save(staleRecord)
        let bootstrap = waitFor { completion in controller.bootstrap(completion: completion) }
        check(bootstrap == .staleMarker, "dead owner marker should be detected as stale")

        let choice = waitFor { completion in controller.resolveStaleMarker(.turnOffNow, completion: completion) }
        check(choice == .failed(L("error.passwordRuleMissing")) || choice == .succeeded,
              "resolving a stale marker should return a user-visible result")
        check(backend.setCalls.contains(where: { $0.enabled == false }) == true, "turn-off now should ask the backend")

        try? FileManager.default.removeItem(at: temporaryStoreDirectory)
    }

    /// Automatic turn-on can no longer prompt, so its "cancelled" wording must not exist.
    /// `rawValue` falls back to the key itself, so an unchanged value means the key is gone.
    private static func testRemovedAutoCancelledKey() {
        for language in LocalizationTable.supportedLanguages {
            check(LocalizationTable.rawValue("auto.cancelled", language: language) == "auto.cancelled",
                  "auto.cancelled must be removed from \(language)")
            check(LocalizationTable.rawValue("error.processStartTime", language: language) != "error.processStartTime",
                  "error.processStartTime must exist in \(language)")
        }
    }

    /// The `sudo -l` check must match each command exactly, not as a substring.
    private static func testExactSudoersMatching() {
        let on = SudoersInstaller.allowedOnCommand
        let off = SudoersInstaller.allowedCommand
        let exact = "Matching Defaults entries for tester\n    (root) NOPASSWD: /usr/bin/pmset -a disablesleep 1, /usr/bin/pmset -a disablesleep 0\n"
        check(SudoersInstaller.isPasswordless(on, in: exact) && SudoersInstaller.isPasswordless(off, in: exact),
              "exact on and off entries must both be recognized as passwordless")
        check(!SudoersInstaller.isPasswordless(on, in: "    (root) NOPASSWD: /usr/bin/pmset -a disablesleep 10\n"),
              "a longer value must not match disablesleep 1")
        check(!SudoersInstaller.isPasswordless(on, in: "    (root) NOPASSWD: /usr/bin/pmset -a disablesleep 1 --force\n"),
              "extra arguments must not match the exact command")
        check(!SudoersInstaller.isPasswordless(on, in: "    (root) PASSWD: /usr/bin/pmset -a disablesleep 1\n"),
              "an entry that still asks for a password must not count")
        check(!SudoersInstaller.isPasswordless(on, in: "    (root) NOPASSWD: /usr/bin/pmset -a disablesleep 0\n"),
              "a turn-off-only entry must not allow turn-on")
        check(!SudoersInstaller.isPasswordless(off, in: "    (root) NOPASSWD: /opt/tools/pmset -a disablesleep 0\n"),
              "a different binary must not match")
    }

    /// A failed power read must not keep showing the last reading as the current state.
    private static func testUnavailableReadingIsNotOnOrOff() {
        let temporaryStoreDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HeatGuardSelftest-\(UUID().uuidString)")
        let store = OwnershipStore(fileURL: temporaryStoreDirectory.appendingPathComponent("state.json"))
        let backend = ScriptedPowerBackend(reading: PowerReading(sleepDisabled: true))
        let controller = PowerController(backend: backend, store: store, cpuSampler: FixedCPUSampler(10),
                                         temperatureSampler: fixedTemperature(40))
        _ = waitFor { completion in controller.bootstrap(completion: completion) }
        backend.failsReads = true
        waitFor { completion in controller.sampleNow { _ in completion(()) } }
        let state = controller.status()
        check(state.available == false, "a failed power read must mark the state unavailable")
        check(state.sleepPrevented == false, "an unavailable state must not present the last reading as on")
        check(StatusIcon.appearance(for: state).symbolName == StatusIcon.unknownSymbol,
              "an unavailable state must show the unknown glyph, not the filled or empty cup")
        try? FileManager.default.removeItem(at: temporaryStoreDirectory)
    }

    /// Safety counters from before sleep must not feed a cutoff after wake, and a sample
    /// that was in flight across the wake must be dropped when it lands.
    private static func testWakeResetsSafetyCounters() {
        let temporaryStoreDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HeatGuardSelftest-\(UUID().uuidString)")
        let store = OwnershipStore(fileURL: temporaryStoreDirectory.appendingPathComponent("state.json"))
        let backend = ScriptedPowerBackend(reading: PowerReading(sleepDisabled: false))
        // Every sample reads a red CPU, so the counter climbs by one per sample.
        let controller = PowerController(backend: backend, store: store, cpuSampler: FixedCPUSampler(100),
                                        temperatureSampler: fixedTemperature(40))
        _ = waitFor { completion in controller.bootstrap(completion: completion) }
        _ = waitFor { completion in controller.enableSleep(completion: completion) }
        let samples = Settings.current.consecutiveSamples
        check(samples >= 2, "the wake test needs at least two consecutive samples, got \(samples)")

        for _ in 1..<max(samples, 2) {
            waitFor { completion in controller.sampleNow { _ in completion(()) } }
        }
        controller.resetAfterSleep()
        waitFor { completion in controller.sampleNow { _ in completion(()) } }
        check(backend.reading.sleepDisabled, "a sample after wake must not cut off on counts from before sleep")

        // A read started before the reset and answered after it must not count either.
        controller.resetAfterSleep()
        for _ in 1..<max(samples, 2) {
            waitFor { completion in controller.sampleNow { _ in completion(()) } }
        }
        backend.holdsReads = true
        controller.sampleNow()
        controller.resetAfterSleep()
        backend.holdsReads = false
        _ = backend.releasePendingReads()
        check(backend.reading.sleepDisabled, "a pre-sleep sample that lands after wake must be dropped")
        waitFor { completion in controller.sampleNow { _ in completion(()) } }
        check(backend.reading.sleepDisabled, "one fresh sample after wake must not trigger a cutoff")
        try? FileManager.default.removeItem(at: temporaryStoreDirectory)
    }

    /// Logout, shutdown and signals restore without a prompt. A failed restore keeps
    /// the ownership record so the next launch can recover it.
    private static func testRestoreNeverPromptsAndKeepsRecord() {
        let temporaryStoreDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HeatGuardSelftest-\(UUID().uuidString)")
        let store = OwnershipStore(fileURL: temporaryStoreDirectory.appendingPathComponent("state.json"))
        let backend = FakePowerBackend(reading: PowerReading(sleepDisabled: false))
        let controller = PowerController(backend: backend, store: store, cpuSampler: FixedCPUSampler(10),
                                         temperatureSampler: fixedTemperature(40))
        _ = waitFor { completion in controller.bootstrap(completion: completion) }
        _ = waitFor { completion in controller.enableSleep(completion: completion) }
        backend.setResult = .failed("simulated missing passwordless rule")
        for trigger in [RestoreTrigger.signal, .logoutOrShutdown] {
            let result = waitFor { completion in
                controller.restoreIfOwned(for: trigger, allowPrompt: false, completion: completion)
            }
            check(result == .failed("simulated missing passwordless rule"),
                  "a failed restore on \(trigger) must be reported")
            check(backend.setCalls.last?.allowPrompt == false,
                  "restore on \(trigger) must not open an administrator prompt")
            check(store.load() != nil, "a failed restore on \(trigger) must keep the ownership record")
        }
        try? FileManager.default.removeItem(at: temporaryStoreDirectory)
    }

    /// Logout, shutdown and restart must be recognized so they never prompt; a plain Quit must not.
    private static func testTerminationPolicy() {
        let systemReasons = [kAELogOut, kAEReallyLogOut, kAEShowRestartDialog,
                             kAERestart, kAEShowShutdownDialog, kAEShutDown]
        for reason in systemReasons {
            check(TerminationPolicy.isSystemTermination(quitReason: UInt32(truncatingIfNeeded: reason),
                                                         powerOffNoticed: false),
                  "quit reason \(reason) must count as logout/shutdown/restart")
        }
        check(TerminationPolicy.isSystemTermination(quitReason: nil, powerOffNoticed: true),
              "a power-off notice alone must count as logout/shutdown/restart")
        check(!TerminationPolicy.isSystemTermination(quitReason: nil, powerOffNoticed: false),
              "a user Quit without a quit reason must allow the prompt")
        check(!TerminationPolicy.isSystemTermination(quitReason: 0, powerOffNoticed: false),
              "an empty quit reason must allow the prompt")
    }

    /// A stuck sample is abandoned so the next one can start, and its late answer is ignored.
    private static func testSampleGateAbandonsStuckSample() {
        var gate = SampleGate()
        guard let first = gate.begin() else {
            check(false, "the first sample must be allowed to start")
            return
        }
        check(gate.begin() == nil, "a second sample must wait while one is in flight")
        gate.abandon()
        guard let second = gate.begin() else {
            check(false, "polling must resume after the stuck sample is abandoned")
            return
        }
        check(!gate.finish(first), "a late answer from the abandoned sample must be ignored")
        check(gate.finish(second), "the current sample's answer must be accepted")
        check(gate.current == nil, "the gate must be free after the current sample finishes")
    }

    /// No ownership record may be written without a process start time, or it could never be claimed.
    private static func testOwnershipRefusesUnknownStartTime() {
        let store = OwnershipStore(fileURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("HeatGuardStartTime-\(UUID().uuidString)/state.json"))
        do {
            try store.save(OwnershipRecord(pid: 1, processStartTime: 0, enabledAt: Date()))
            check(false, "a record without a process start time must not be saved")
        } catch {
            check(store.load() == nil, "a refused record must not leave a file behind")
            check((error as? LocalizedError)?.errorDescription == L("error.processStartTime"),
                  "the refusal must carry the localized message")
        }
    }

    /// A helper that exits normally returns its output. A timed-out one replies at the
    /// timeout even when a background grandchild keeps the pipes open.
    private static func testProcessRunnerTimeoutFinishes() {
        let echo: ProcessResult? = waitFor { completion in
            ProcessRunner.run("/bin/echo", ["hi"], timeout: 5) { completion($0) }
        }
        check(echo?.status == 0 && echo?.stdout == "hi\n", "a normal helper run must return its output")

        let started = Date()
        let stuck: ProcessResult? = waitFor { completion in
            ProcessRunner.run("/bin/sh", ["-c", "sleep 3 & sleep 3"], timeout: 1) { completion($0) }
        }
        check(stuck == nil, "a timed-out helper must report failure")
        check(Date().timeIntervalSince(started) < 2.5,
              "a timed-out helper must reply at the timeout, not wait for a grandchild holding its pipes")
    }

    // MARK: - Sponsor link rules

    /// One bad stored value must reset only its own field, not every setting.
    private static func testSanitizedSettingsKeepValidValues() {
        var stored = AppSettings()
        stored.yellowCPU = 60
        stored.redCPU = 90
        stored.autoOffMinutes = 999
        let fixed = Settings.sanitized(stored)
        check(fixed.yellowCPU == 60 && fixed.redCPU == 90, "valid CPU thresholds must survive")
        check(fixed.autoOffMinutes == AppSettings().autoOffMinutes, "invalid timer must reset to its default")
        check(fixed.isValid, "sanitized settings must be valid")
    }

    /// The display-awake assertion must be idempotent, and the last-stop record must
    /// round-trip the reason and time.
    private static func testDisplayAwakeAndLastStop() {
        let awake = DisplayAwake()
        awake.setActive(true)
        awake.setActive(true)
        awake.setActive(false)
        awake.setActive(false)
        Settings.recordStop("selftest reason", at: Date(timeIntervalSince1970: 1_000))
        let stop = Settings.lastStop()
        check(stop?.reason == "selftest reason", "last stop must keep the reason")
        check(stop?.date == Date(timeIntervalSince1970: 1_000), "last stop must keep the time")
    }

    /// The sponsor entry must exist only when a real destination is configured,
    /// and must never open a scheme other than http/https.
    private static func testSponsorLinkRules() {
        check(SponsorLink.resolvedDestination(rawValue: "https://example.com/sponsor")?
              .absoluteString == "https://example.com/sponsor",
              "a plain https sponsor URL should be accepted")
        check(SponsorLink.resolvedDestination(rawValue: "example.com/sponsor")?
              .absoluteString == "https://example.com/sponsor",
              "a scheme-less sponsor URL should be completed with https")
        check(SponsorLink.resolvedDestination(rawValue: "http://example.com") != nil,
              "http is still an allowed sponsor scheme")

        for missing in ["", "   ", nil] {
            check(SponsorLink.resolvedDestination(rawValue: missing) == nil,
                    "empty or missing sponsor value must hide the entry")
        }
        check(SponsorLink.resolvedDestination(rawValue: "SPONSOR_URL_TBD") == nil,
              "the SPONSOR_URL_TBD placeholder must hide the sponsor entry")
        check(SponsorLink.resolvedDestination(rawValue: "https://example.com/SPONSOR_URL_TBD") == nil,
              "a URL containing the placeholder must not open")
        check(SponsorLink.resolvedDestination(rawValue: "javascript:alert(1)") == nil,
              "javascript: must not be openable as a sponsor link")
        check(SponsorLink.resolvedDestination(rawValue: "file:///etc/passwd") == nil,
              "file: must not be openable as a sponsor link")
        check(SponsorLink.resolvedDestination(rawValue: "mailto:someone@example.com") == nil,
              "mailto: must not be openable as a sponsor link")
        check(SponsorLink.resolvedDestination(rawValue: "not a url with spaces") == nil,
              "a malformed sponsor URL must be rejected")

        // Menu and About keys stay in step for both languages.
        check(!L("menu.sponsor.kofi").isEmpty && !L("menu.sponsor.local").isEmpty
              && !L("about.sponsor.kofi").isEmpty && !L("about.sponsor.local").isEmpty,
              "Ko-fi and 歐付寶 sponsor labels must be localized")
    }

    /// Automatic on/off rules: parsing, edge-triggered enable, exit question
    /// after a watched tool ran (no grace period), manual-off respect, safety blockers, and CLI process matching.
    private static func testAutoTriggerRules() {
        check(TriggerItem.parse("cli:claude") == .cli("claude"), "cli: prefix should parse as a CLI trigger")
        check(TriggerItem.parse("app:Cursor") == .app("Cursor"), "app: prefix should parse as a GUI trigger")
        check(TriggerItem.parse(" codex ") == .cli("codex"), "a bare name should default to a CLI trigger")
        check(TriggerItem.parse("") == nil, "an empty trigger must be rejected")
        check(TriggerItem.parse("a/b") == nil, "a trigger containing a slash must be rejected")
        check(TriggerItem.parse(String(repeating: "x", count: TriggerItem.maxLength + 1)) == nil,
              "an oversized trigger must be rejected")

        // No grace period: the exit question comes on the first poll after a watched tool exits.
        var state = AutoTriggerState()
        check(AutoTriggerPolicy.evaluate(active: true, sleepDisabled: false, state: &state) == .enable,
              "the first active poll should request enable")
        check(AutoTriggerPolicy.evaluate(active: true, sleepDisabled: false, state: &state) == .none,
              "a failed or cancelled enable must not be repeated within the same run")
        check(AutoTriggerPolicy.evaluate(active: true, sleepDisabled: true, state: &state) == .none,
              "an already-enabled session should not be enabled again")
        check(AutoTriggerPolicy.evaluate(active: false, sleepDisabled: true, state: &state) == .disable,
              "a watched tool that ran during the session must ask on the first poll after it exits")
        check(AutoTriggerPolicy.evaluate(active: false, sleepDisabled: true, state: &state) == .none,
              "the exit question is asked once per exit, not on every poll")

        var manual = AutoTriggerState()
        _ = AutoTriggerPolicy.evaluate(active: true, sleepDisabled: false, state: &manual)
        check(AutoTriggerPolicy.evaluate(active: true, sleepDisabled: false, state: &manual) == .none,
              "a manual turn-off during a running trigger must not be overridden")
        check(AutoTriggerPolicy.evaluate(active: false, sleepDisabled: false, state: &manual) == .none,
              "a session that is already off must not be asked about")
        var quietManual = AutoTriggerState()
        check(AutoTriggerPolicy.evaluate(active: false, sleepDisabled: true, state: &quietManual) == .none,
              "a manual session no watched tool ran during must never be asked about")
        var ranManual = AutoTriggerState()
        check(AutoTriggerPolicy.evaluate(active: true, sleepDisabled: true, state: &ranManual) == .none,
              "a watched tool starting inside a manual session must not enable again")
        check(AutoTriggerPolicy.evaluate(active: false, sleepDisabled: true, state: &ranManual) == .disable,
              "a manual session should be asked about once a watched tool ran in it and exited")

        var restarted = AutoTriggerState()
        _ = AutoTriggerPolicy.evaluate(active: true, sleepDisabled: false, state: &restarted)
        _ = AutoTriggerPolicy.evaluate(active: false, sleepDisabled: false, state: &restarted)
        check(AutoTriggerPolicy.evaluate(active: true, sleepDisabled: false, state: &restarted) == .enable,
              "a new trigger run after a gap should be allowed to enable again")

        // The exit question needs its setting, a complete passwordless rule, and an owned session.
        check(AutoTriggerPolicy.exitPromptAllowed(turnOffEnabled: true, ruleState: .onAndOff, ownsSession: true),
              "the exit question is allowed with the setting, the full rule and an owned session")
        check(!AutoTriggerPolicy.exitPromptAllowed(turnOffEnabled: true, ruleState: .offOnly, ownsSession: true),
              "an off-only rule must not allow the exit question")
        check(!AutoTriggerPolicy.exitPromptAllowed(turnOffEnabled: true, ruleState: .none, ownsSession: true),
              "no rule must not allow the exit question")
        check(!AutoTriggerPolicy.exitPromptAllowed(turnOffEnabled: false, ruleState: .onAndOff, ownsSession: true),
              "the exit question is off when its setting is off")
        check(!AutoTriggerPolicy.exitPromptAllowed(turnOffEnabled: true, ruleState: .onAndOff, ownsSession: false),
              "a session HeatGuard does not own must never be asked about")

        var settings = AppSettings()
        settings.turnOffWhenUnplugged = false
        check(AutoTriggerPolicy.enableBlocker(thermal: .serious, batteryPercent: 90, onAC: true,
                                              settings: settings) == .thermal,
              "automatic enable must be blocked under serious thermal pressure")
        settings.batteryCutoffPercent = 20
        check(AutoTriggerPolicy.enableBlocker(thermal: .nominal, batteryPercent: 15, onAC: false,
                                              settings: settings) == .battery,
              "automatic enable must be blocked when a battery cutoff would fire at once")
        check(AutoTriggerPolicy.enableBlocker(thermal: .nominal, batteryPercent: 15, onAC: true,
                                              settings: settings) == nil,
              "a low battery on AC power must not block automatic enable")

        let ps = """
        /usr/local/bin/claude --resume
        /usr/bin/node /opt/homebrew/bin/codex exec
        /Applications/Cursor.app/Contents/MacOS/Cursor
        /bin/zsh -l
        """
        check(AutoTriggerPolicy.cliMatches(psArgsOutput: ps, names: ["claude", "codex", "aider"])
              == ["claude", "codex"],
              "CLI matching should find direct binaries and script launchers, and nothing else")
        check(AutoTriggerPolicy.cliMatches(psArgsOutput: "/usr/bin/grep claude", names: ["claude"]).isEmpty,
              "a process merely mentioning a name in its arguments must not match")
    }

    /// M3: once an automatic turn-off has failed (for example the rule was removed mid-session),
    /// the timer question must not be asked again on every sample.
    private static func testAutoOffFailureDoesNotRepeatPrompt() {
        let temporaryStoreDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HeatGuardSelftest-\(UUID().uuidString)")
        let store = OwnershipStore(fileURL: temporaryStoreDirectory.appendingPathComponent("state.json"))
        let backend = FakePowerBackend(reading: PowerReading(sleepDisabled: false))
        var now = Date()
        let controller = PowerController(backend: backend, store: store, cpuSampler: FixedCPUSampler(10),
                                         temperatureSampler: fixedTemperature(40), clock: { now })
        _ = waitFor { completion in controller.bootstrap(completion: completion) }
        _ = waitFor { completion in controller.enableSleep(completion: completion) }
        // Three hours later a two-hour timer (with the complete rule) has run out.
        setAutoOff(minutes: 120)
        controller.automationAllowed = true
        now = now.addingTimeInterval(3 * 3600)
        var prompts = 0
        controller.onTimerExpired = { prompts += 1 }
        let first: CutoffDecision? = waitFor { completion in controller.sampleNow { completion($0) } }
        check(first?.reason == .timer, "the expired timer must produce the timer decision, got \(String(describing: first?.reason))")
        check(prompts == 1, "the first expired sample must ask once, asked \(prompts) times")

        // The unanswered question turns sleep off automatically, and that fails (no passwordless rule).
        backend.setResult = .failed("simulated missing passwordless rule")
        _ = waitFor { completion in controller.disableSleep(manual: false, completion: completion) }
        check(controller.hasPendingAutoOff, "a failed automatic turn-off must leave the failure pending")
        for _ in 0..<5 {
            let _: CutoffDecision? = waitFor { completion in controller.sampleNow { completion($0) } }
        }
        check(prompts == 1, "after a failed automatic turn-off the timer question must not repeat, asked \(prompts) times")
        let automaticOffs = backend.setCalls.filter { !$0.enabled }.count
        check(automaticOffs == 1, "after a failed automatic turn-off no further attempt may follow, got \(automaticOffs)")
        try? FileManager.default.removeItem(at: temporaryStoreDirectory)
    }

    /// Relaunch: an adopted session starts its auto-off countdown again from now, both for a
    /// marker of this process and for a stale marker the user chose to keep.
    private static func testAdoptRestartsCountdown() {
        let temporaryStoreDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HeatGuardSelftest-\(UUID().uuidString)")
        let store = OwnershipStore(fileURL: temporaryStoreDirectory.appendingPathComponent("state.json"))
        let threeHoursAgo = Date().addingTimeInterval(-3 * 3600)
        setAutoOff(minutes: 120)

        try? store.save(store.currentRecord(enabledAt: threeHoursAgo))
        let ownBackend = FakePowerBackend(reading: PowerReading(sleepDisabled: true))
        let owned = PowerController(backend: ownBackend, store: store, cpuSampler: FixedCPUSampler(10),
                                    temperatureSampler: fixedTemperature(40))
        owned.automationAllowed = true
        let outcome = waitFor { completion in owned.bootstrap(completion: completion) }
        check(outcome == .currentlyOwned, "a marker of this process should be adopted, got \(outcome)")
        check((owned.autoOffRemainingSeconds() ?? -1) > 119 * 60,
              "an adopted session must restart its countdown, remaining \(owned.autoOffRemainingSeconds() ?? -1) s")
        check(abs((store.load()?.enabledAt.timeIntervalSinceNow ?? 999)) < 5,
              "the adopted start time must be saved as now")

        try? store.save(OwnershipRecord(pid: Int32.max, processStartTime: 1, enabledAt: threeHoursAgo))
        let staleBackend = FakePowerBackend(reading: PowerReading(sleepDisabled: true))
        let stale = PowerController(backend: staleBackend, store: store, cpuSampler: FixedCPUSampler(10),
                                    temperatureSampler: fixedTemperature(40))
        stale.automationAllowed = true
        let staleOutcome = waitFor { completion in stale.bootstrap(completion: completion) }
        check(staleOutcome == .staleMarker, "a dead owner's marker should be stale, got \(staleOutcome)")
        let adopt = waitFor { completion in stale.resolveStaleMarker(.keepAndAdopt, completion: completion) }
        check(adopt == .succeeded, "keeping and adopting the stale session should succeed")
        check((stale.autoOffRemainingSeconds() ?? -1) > 119 * 60,
              "an adopted stale session must restart its countdown, remaining \(stale.autoOffRemainingSeconds() ?? -1) s")
        try? FileManager.default.removeItem(at: temporaryStoreDirectory)
    }

    /// Automation is gated by the complete passwordless rule. Only `onAndOff` counts.
    private static func testRuleGatesAutomation() {
        check(PasswordlessRuleState.onAndOff.canAutomate, "a complete rule must allow automation")
        check(!PasswordlessRuleState.offOnly.canAutomate, "an off-only rule must not allow automation")
        check(!PasswordlessRuleState.none.canAutomate, "no rule must not allow automation")
        // Runtime gate used by auto-enable and the auto-off timer. An unknown state counts as no rule.
        check(AutoTriggerPolicy.automationAllowed(ruleState: nil) == false,
              "an unknown rule state must not allow automation")
        check(AutoTriggerPolicy.automationAllowed(ruleState: PasswordlessRuleState.none) == false,
              "no rule must not allow automatic turn-on")
        check(AutoTriggerPolicy.automationAllowed(ruleState: PasswordlessRuleState.offOnly) == false,
              "an off-only rule must not allow automatic turn-on")
        check(AutoTriggerPolicy.automationAllowed(ruleState: PasswordlessRuleState.onAndOff),
              "a complete rule must allow automatic turn-on")
    }

    /// Writes an explicit auto-off duration into the isolated preferences. The default is off.
    private static func setAutoOff(minutes: Int) {
        var settings = Settings.current
        settings.autoOffMinutes = minutes
        Settings.save(settings)
    }

    /// The timer and automation follow the complete rule at runtime. Without it the
    /// countdown never starts, never expires into a question, and shows no remaining time.
    /// Safety cutoffs keep working either way.
    private static func testRuntimeRuleGating() {
        setAutoOff(minutes: 120)
        let temporaryStoreDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HeatGuardSelftest-\(UUID().uuidString)")
        let store = OwnershipStore(fileURL: temporaryStoreDirectory.appendingPathComponent("state.json"))
        let backend = FakePowerBackend(reading: PowerReading(sleepDisabled: false))
        var now = Date()
        let controller = PowerController(backend: backend, store: store, cpuSampler: FixedCPUSampler(10),
                                         temperatureSampler: fixedTemperature(40), clock: { now })
        _ = waitFor { completion in controller.bootstrap(completion: completion) }
        _ = waitFor { completion in controller.enableSleep(completion: completion) }
        now = now.addingTimeInterval(3 * 3600)
        var prompts = 0
        controller.onTimerExpired = { prompts += 1 }

        check(controller.automationAllowed == false, "the timer gate must start closed")
        let closed: CutoffDecision? = waitFor { completion in controller.sampleNow { completion($0) } }
        check(closed?.reason != .timer, "without the complete rule an expired timer must not cut off")
        check(prompts == 0, "without the complete rule the timer question must not be asked, asked \(prompts) times")
        check(controller.autoOffRemainingSeconds() == nil, "without the complete rule no countdown may be shown")

        controller.automationAllowed = true
        check(controller.autoOffRemainingSeconds() == 0, "with the complete rule the countdown must be shown")
        let open: CutoffDecision? = waitFor { completion in controller.sampleNow { completion($0) } }
        check(open?.reason == .timer && prompts == 1,
              "with the complete rule an expired timer must ask once, got \(String(describing: open?.reason)), asked \(prompts) times")

        controller.automationAllowed = false
        check(controller.autoOffRemainingSeconds() == nil, "removing the rule must hide the countdown at once")
        try? FileManager.default.removeItem(at: temporaryStoreDirectory)

        // A red CPU streak still cuts sleep prevention off without the complete rule.
        let safetyDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HeatGuardSelftest-\(UUID().uuidString)")
        let safetyBackend = FakePowerBackend(reading: PowerReading(sleepDisabled: false))
        let safety = PowerController(backend: safetyBackend,
                                     store: OwnershipStore(fileURL: safetyDirectory.appendingPathComponent("state.json")),
                                     cpuSampler: FixedCPUSampler(100),
                                     temperatureSampler: fixedTemperature(nil))
        _ = waitFor { completion in safety.bootstrap(completion: completion) }
        _ = waitFor { completion in safety.enableSleep(completion: completion) }
        var lastCutoff: CutoffDecision?
        for _ in 0..<max(1, Settings.current.consecutiveSamples) {
            lastCutoff = waitFor { completion in safety.sampleNow { completion($0) } }
        }
        check(lastCutoff?.reason == .cpu,
              "a safety cutoff must work without the complete rule, got \(String(describing: lastCutoff?.reason))")
        try? FileManager.default.removeItem(at: safetyDirectory)
    }

    /// The default auto-off is off. The self-test runs on its own preferences suite,
    /// never on the user's standard domain.
    private static func testAutoOffDefaultIsOffAndIsolated() {
        check(AppSettings().autoOffMinutes == 0, "the default auto-off must be off (0)")
        check(AutoOffOption(rawValue: 0) == .off, "off must be a valid auto-off option")
        // A fresh suite shows only the registered default, not values earlier checks wrote.
        let freshName = "com.heatguard.selftest.defaults.\(UUID().uuidString)"
        if let fresh = UserDefaults(suiteName: freshName) {
            let previous = Settings.defaults
            Settings.defaults = fresh
            Settings.registerDefaults()
            check(Settings.current.autoOffMinutes == 0, "the registered default auto-off must be off (0)")
            Settings.defaults = previous
            fresh.removePersistentDomain(forName: freshName)
        } else {
            check(false, "could not create a fresh preferences suite for the default check")
        }
        check(Settings.defaults !== UserDefaults.standard,
              "the self-test must not read or write the user's standard preferences")
    }

    /// The grace period and the old AI-start and countdown wording are gone in every language.
    private static func testGraceAndOldPromptKeysRemoved() {
        let removed = ["settings.auto.grace", "settings.auto.grace.60", "settings.auto.grace.prefix",
                       "settings.auto.help", "prompt.ai.title", "prompt.ai.body",
                       "prompt.suspend.countdown", "prompt.confirm.countdown"]
        let retiredWording = ["寬限", "猶予", "유예", "指定程式", "指定したアプリ", "grace"]
        for language in LocalizationTable.supportedLanguages {
            for key in removed {
                check(LocalizationTable.rawValue(key, language: language) == key,
                      "\(key) must be removed from \(language)")
            }
            for key in ["settings.auto.turnOff", "auto.off.body", "stop.autoTrigger", "settings.auto.enable"] {
                let text = LocalizationTable.rawValue(key, language: language)
                check(!retiredWording.contains(where: { text.lowercased().contains($0.lowercased()) }),
                      "\(key) must not mention the grace period in \(language): \(text)")
            }
        }
    }

    /// Prompt choices and the countdown labels exist in every language, and the countdown has its number.
    private static func testPromptChoicesAndCountdownKeys() {
        for language in LocalizationTable.supportedLanguages {
            for key in ["settings.auto.requiresRule", "prompt.aiRunning", "prompt.exit.title", "prompt.exit.body",
                        "prompt.option.keep", "prompt.option.stopNow", "prompt.option.extend1", "prompt.option.extend2",
                        "prompt.option.suspend", "notice.aiExited.body", "prompt.idle.title", "prompt.idle.body",
                        "auto.off.idleBody", "stop.aiIdle", "hover.autoOff", "hover.remaining",
                        "hover.unavailable", "hover.sleeping", "hover.external", "hover.cpuTemp", "hover.cpuLoad",
                        "hover.activeTime", "hover.power"] {
                check(LocalizationTable.rawValue(key, language: language) != key,
                      "\(key) must exist in \(language)")
            }
            for key in ["prompt.exit.countdown", "prompt.timer.countdown", "prompt.timer.body", "prompt.idle.body", "hover.remaining", "prompt.aiRunning"] {
                let text = LocalizationTable.rawValue(key, language: language)
                check(text.components(separatedBy: "%@").count == 2,
                      "\(key) must take exactly one value in \(language)")
            }
        }
    }

    /// The one-line menu status, the Settings threshold hint and the manual update button
    /// exist in every language, and the retired menu and About keys are gone.
    private static func testMenuStatusAndSettingsHintKeys() {
        for language in LocalizationTable.supportedLanguages {
            for key in ["menu.status.active", "menu.status.activeTimer", "menu.status.activeAI",
                        "menu.status.aiGeneric", "settings.thresholds.help", "settings.updates.manual"] {
                check(LocalizationTable.rawValue(key, language: language) != key,
                      "\(key) must exist in \(language)")
            }
            check(LocalizationTable.rawValue("menu.status.activeTimer", language: language).contains("%@"),
                  "menu.status.activeTimer must take the remaining time in \(language)")
            check(LocalizationTable.rawValue("menu.status.activeAI", language: language).contains("%@"),
                  "menu.status.activeAI must take the AI names in \(language)")
            for key in ["menu.status.enabled", "menu.status.enabledOwned", "menu.autoTimer.remaining",
                        "menu.autoTimer.otherOwner", "menu.checkUpdates", "about.charity"] {
                check(LocalizationTable.rawValue(key, language: language) == key,
                      "\(key) must be removed from \(language)")
            }
        }
    }

    private static func testMacmonTemperatureParsing() {
        check(MacmonTemperature.parseTemperature("{\"temp\":{\"cpu_temp_avg\":42.5}}")! == 42.5,
              "macmon temperature should parse from the temp object")
        check(MacmonTemperature.parseTemperature("{\"temp\":{}}") == nil,
              "a macmon line without cpu_temp_avg must be unavailable, not zero")
        check(MacmonTemperature.parseTemperature("not json") == nil,
              "a malformed macmon line must be unavailable")
        // Intel builds resolve nil by construction; Apple Silicon resolves a
        // bundled or Homebrew macmon when one is present.
        #if arch(arm64)
        _ = MacmonTemperature.path()
        #else
        check(MacmonTemperature.path() == nil, "Intel builds must not resolve a macmon path")
        #endif
    }

    /// Waits for an async callback, but never forever. A test whose callback
    /// never arrives used to block the whole suite with no output; it now fails
    /// loudly with a non-zero exit instead of hanging.
    private static func waitFor<T>(_ seconds: TimeInterval = 15,
                                   _ block: (@escaping (T) -> Void) -> Void) -> T {
        let semaphore = DispatchSemaphore(value: 0)
        var result: T!
        block { value in
            result = value
            semaphore.signal()
        }
        guard semaphore.wait(timeout: .now() + seconds) == .success else {
            print("SELFTEST FAIL: a test callback never arrived within \(Int(seconds))s "
                  + "(the test would have hung forever)")
            exit(2)
        }
        return result
    }
}
