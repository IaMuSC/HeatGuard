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
        testEscaping()
        testSudoersGeneration()
        testSafetyPolicy()
        testOwnershipAndRestore()
        testNeverDisableForeignState()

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
        check(L.missingKeys().isEmpty, "localization tables differ: \(L.missingKeys())")
        let percentage = L("settings.cpuYellow")
        check(percentage == "黃燈：CPU 忙碌度 (%)" || percentage == "Yellow: CPU usage (%)",
              "settings.cpuYellow did not render percent sign: \(percentage)")
        check(L("menu.quit").isEmpty == false, "menu.quit is empty")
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
    }

    private static func testSudoersGeneration() {
        guard let script = SudoersInstaller.generateInstallScript(tempPath: "/tmp/heat-guard.sudoers",
                                                                   username: "tester") else {
            check(false, "could not generate install script")
            return
        }
        check(script.contains("/usr/bin/install -m 0440 -o root -g wheel"), "install script lacks mode/ownership")
        check(script.contains("'/tmp/heat-guard.sudoers'"), "install script lacks quoted temp path")
        check(script.contains("'/etc/sudoers.d/heatguard-off'"), "install script lacks target path")
        check(script.contains("with administrator privileges"), "install script lacks administrator privileges")
        check(!script.contains("/usr/bin/pmset -a disablesleep 1"), "install script accidentally allows enabling no-sleep")
    }

    private static func testSafetyPolicy() {
        var counters = SampleCounters()
        let settings = AppSettings()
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
        for _ in 1...10 {
            let decision = SafetyPolicy.evaluate(input: CutoffInput(cpuBusy: 99,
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

        var unplugSettings = AppSettings()
        unplugSettings.consecutiveSamples = 3
        unplugSettings.turnOffOnUnplug = true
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
                                                             enabledAt: Date(timeIntervalSince1970: 9_000)),
                                           settings: timerSettings,
                                           counters: &counters)
        let remaining = SafetyPolicy.remainingSeconds(now: Date(timeIntervalSince1970: 10_000),
                                                     enabledAt: Date(timeIntervalSince1970: 9_000),
                                                     settings: timerSettings)
        check(timer.shouldAutoOff && timer.reason == .timer, "expired auto-off timer must cut off")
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

    private static func testOwnershipAndRestore() {
        let temporaryStoreDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HeatGuardSelftest-\(UUID().uuidString)")
        let store = OwnershipStore(fileURL: temporaryStoreDirectory.appendingPathComponent("state.json"))
        let backend = FakePowerBackend(reading: PowerReading(sleepDisabled: false))
        let controller = PowerController(backend: backend,
                                         store: store,
                                         cpuSampler: FixedCPUSampler(10),
                                         temperatureSampler: fixedTemperature(40))

        let enableResult = await(controller.enableSleep)
        check(enableResult == .succeeded, "fake backend enable should succeed")
        check(backend.setCalls.contains(where: { $0.enabled }) == true, "enable was not sent to the backend")
        check(store.load() != nil, "ownership marker was not written after enabling")
        check(controller.ownsSleepDisabled == true, "controller should own sleep after enabling")

        let restoreResult = await(controller.restoreIfOwned)
        check(restoreResult == .succeeded, "restore should succeed")
        check(backend.setCalls.contains(where: { $0.enabled == false }) == true, "restore did not send disable")
        check(store.load() == nil, "ownership marker was not cleared after restore")
        check(controller.ownsSleepDisabled == false, "controller should not own sleep after restore")

        try? FileManager.default.removeItem(at: temporaryStoreDirectory)
    }

    private static func testNeverDisableForeignState() {
        let temporaryStoreDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HeatGuardSelftest-\(UUID().uuidString)")
        let store = OwnershipStore(fileURL: temporaryStoreDirectory.appendingPathComponent("state.json"))
        let backend = FakePowerBackend(reading: PowerReading(sleepDisabled: true))
        let controller = PowerController(backend: backend,
                                         store: store,
                                         cpuSampler: FixedCPUSampler(99),
                                         temperatureSampling: fixedTemperature(90))

        let bootstrap = await(controller.bootstrap)
        check(bootstrap == .enabledBySomethingElse, "missing marker should mean enabled by something else")
        let enable = await(controller.enableSleep)
        check(enable != .succeeded, "HeatGuard must not claim a state it did not enable")
        _ = await(controller.sampleNow)
        check(backend.setCalls.isEmpty, "automatic safety cutoffs attempted to change a foreign sleep state")

        let manual = await { completion in controller.disableSleep(manual: true, completion: completion) }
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
        let staleRecord = OwnershipRecord(pid: 1, processStartTime: 0, enabledAt: Date(timeIntervalSince1970: 10))
        try? store.save(staleRecord)
        let bootstrap = await(controller.bootstrap)
        check(bootstrap == .staleMarker, "dead owner marker should be detected as stale")

        let choice = await(controller.resolveStaleMarker(.turnOffNow))
        check(choice == .failed(L("error.passwordRuleMissing")) || choice == .succeeded,
              "resolving a stale marker should return a user-visible result")
        check(backend.setCalls.contains(where: { $0.enabled == false }) == true, "turn-off now should ask the backend")

        try? FileManager.default.removeItem(at: temporaryStoreDirectory)
    }

    private static func await<T>(_ block: (@escaping (T) -> Void) -> Void) -> T {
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