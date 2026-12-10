import Foundation

/// Testable self-check used by `--selftest` and `tests/run-tests.sh`.
/// It never touches a real power backend, never runs `pmset`, never runs `sudo`,
/// and never changes macOS sleep settings.
public enum SelfTest {
    private static var failures: [String] = []

    public static func run() -> Int {
        failures.removeAll()
        Settings.registerDefaults()

        testLocalization()
        testPowerStateParsing()
        testSettingsValidation()
        testEscaping()
        testSudoersGeneration()
        testSudoersRuleNameAndCommand()
        testMenuUpdatePolicy()
        testSafetyPolicy()
        testSponsorLinkRules()
        testAutoTriggerRules()
        testMacmonTemperatureParsing()
        testOwnershipStartTimeValidation()
        testOwnershipAndRestore()
        testAllRestoreTriggers()
        testAutomaticOffDoesNotPrompt()
        testNeverDisableForeignState()
        testStaleMarkerOptions()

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
        check(savedRule == "tester ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0",
              "sudoers rule is not exactly the expected string")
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
        if let rule = SudoersInstaller.rule(username: "tester") {
            check(rule.hasSuffix(" " + SudoersInstaller.allowedCommand.joined(separator: " ")),
                  "rule text does not end with the allowed command")
            check(rule.hasPrefix("tester ALL=(root) NOPASSWD: "), "rule text lost the NOPASSWD prefix")
        } else {
            check(false, "rule generation failed for a valid account name")
        }
        if let script = SudoersInstaller.generateInstallScript(tempPath: "/tmp/x.sudoers", username: "tester") {
            check(script.contains("'/etc/sudoers.d/heat-guard-off'"), "install script does not target heat-guard-off")
            check(!script.contains("heatguard-off"), "install script still references the old filename")
        } else {
            check(false, "install script generation failed for a valid account name")
        }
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
        guard let script = SudoersInstaller.generateInstallScript(tempPath: "/tmp/heat-guard.sudoers",
                                                                   username: "tester") else {
            check(false, "could not generate install script")
            return
        }
        check(script.contains("/usr/bin/install -m 0440 -o root -g wheel"), "install script lacks mode/ownership")
        check(script.contains("'/tmp/heat-guard.sudoers'"), "install script lacks quoted temp path")
        check(script.contains("'/etc/sudoers.d/heat-guard-off'"), "install script lacks target path")
        check(script.contains("with administrator privileges"), "install script lacks administrator privileges")
        check(script.contains("/usr/sbin/visudo -cf") && script.contains("/usr/bin/cmp -s")
              && script.contains("root:wheel:440"), "install script validates and protects existing rule")
        check(!script.contains("/usr/bin/pmset -a disablesleep 1"), "install script accidentally allows enabling no-sleep")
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
              "failed automatic restore retains ownership and retries")
        try? FileManager.default.removeItem(at: temporaryStoreDirectory)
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
        let staleRecord = OwnershipRecord(pid: Int32.max, processStartTime: 0, enabledAt: Date(timeIntervalSince1970: 10))
        try? store.save(staleRecord)
        let bootstrap = waitFor { completion in controller.bootstrap(completion: completion) }
        check(bootstrap == .staleMarker, "dead owner marker should be detected as stale")

        let choice = waitFor { completion in controller.resolveStaleMarker(.turnOffNow, completion: completion) }
        check(choice == .failed(L("error.passwordRuleMissing")) || choice == .succeeded,
              "resolving a stale marker should return a user-visible result")
        check(backend.setCalls.contains(where: { $0.enabled == false }) == true, "turn-off now should ask the backend")

        try? FileManager.default.removeItem(at: temporaryStoreDirectory)
    }

    // MARK: - Sponsor link rules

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

    /// Automatic on/off rules: parsing, edge-triggered enable, grace-period
    /// disable, manual-off respect, safety blockers, and CLI process matching.
    private static func testAutoTriggerRules() {
        check(TriggerItem.parse("cli:claude") == .cli("claude"), "cli: prefix should parse as a CLI trigger")
        check(TriggerItem.parse("app:Cursor") == .app("Cursor"), "app: prefix should parse as a GUI trigger")
        check(TriggerItem.parse(" codex ") == .cli("codex"), "a bare name should default to a CLI trigger")
        check(TriggerItem.parse("") == nil, "an empty trigger must be rejected")
        check(TriggerItem.parse("a/b") == nil, "a trigger containing a slash must be rejected")
        check(TriggerItem.parse(String(repeating: "x", count: TriggerItem.maxLength + 1)) == nil,
              "an oversized trigger must be rejected")

        let t0 = Date(timeIntervalSince1970: 1_000_000)
        let grace = 120
        var state = AutoTriggerState()
        check(AutoTriggerPolicy.evaluate(active: true, sleepDisabled: false, now: t0,
                                         graceSeconds: grace, state: &state) == .enable,
              "the first active poll should request enable")
        check(AutoTriggerPolicy.evaluate(active: true, sleepDisabled: false, now: t0.addingTimeInterval(20),
                                         graceSeconds: grace, state: &state) == .none,
              "a failed or cancelled enable must not be repeated within the same run")
        state.autoEnabled = true
        check(AutoTriggerPolicy.evaluate(active: true, sleepDisabled: true, now: t0.addingTimeInterval(40),
                                         graceSeconds: grace, state: &state) == .none,
              "an already-enabled session should not be enabled again")
        check(AutoTriggerPolicy.evaluate(active: false, sleepDisabled: true, now: t0.addingTimeInterval(60),
                                         graceSeconds: grace, state: &state) == .none,
              "a trigger gap shorter than the grace period must not turn sleep off")
        check(AutoTriggerPolicy.evaluate(active: false, sleepDisabled: true, now: t0.addingTimeInterval(100),
                                         graceSeconds: grace, state: &state) == .none,
              "the grace period counts from the last active poll")
        check(AutoTriggerPolicy.evaluate(active: false, sleepDisabled: true, now: t0.addingTimeInterval(160),
                                         graceSeconds: grace, state: &state) == .disable,
              "after the full grace period the automatic session should turn off")

        var manual = AutoTriggerState()
        _ = AutoTriggerPolicy.evaluate(active: true, sleepDisabled: false, now: t0,
                                       graceSeconds: grace, state: &manual)
        check(AutoTriggerPolicy.evaluate(active: true, sleepDisabled: false, now: t0.addingTimeInterval(20),
                                         graceSeconds: grace, state: &manual) == .none,
              "a manual turn-off during a running trigger must not be overridden")
        check(AutoTriggerPolicy.evaluate(active: false, sleepDisabled: false, now: t0.addingTimeInterval(400),
                                         graceSeconds: grace, state: &manual) == .none,
              "a session HeatGuard did not start must never be switched off by triggers")

        var restarted = AutoTriggerState()
        _ = AutoTriggerPolicy.evaluate(active: true, sleepDisabled: false, now: t0,
                                       graceSeconds: grace, state: &restarted)
        _ = AutoTriggerPolicy.evaluate(active: false, sleepDisabled: false, now: t0.addingTimeInterval(10),
                                       graceSeconds: grace, state: &restarted)
        check(AutoTriggerPolicy.evaluate(active: true, sleepDisabled: false, now: t0.addingTimeInterval(20),
                                         graceSeconds: grace, state: &restarted) == .enable,
              "a new trigger run after a gap should be allowed to enable again")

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

    private static func waitFor<T>(_ block: (@escaping (T) -> Void) -> Void) -> T {
        let semaphore = DispatchSemaphore(value: 0)
        var result: T!
        block { value in
            result = value
            semaphore.signal()
        }
        semaphore.wait()
        return result
    }
}
