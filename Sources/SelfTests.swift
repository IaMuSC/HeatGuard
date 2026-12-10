import Foundation

private final class TestPowerBackend: OwnershipPowerBackend {
    var state: Bool?
    var setCalls: [(Bool, Bool)] = []
    var ruleInstalled = false

    init(state: Bool?) { self.state = state }
    func readSleepDisabled() -> Bool? { state }
    func setSleepDisabled(_ enabled: Bool, allowAdministratorPrompt: Bool) -> PowerCommandResult {
        setCalls.append((enabled, allowAdministratorPrompt))
        state = enabled
        return .success
    }
    func passwordlessOffRuleInstalled(for user: String) -> Bool? { ruleInstalled }
    func installPasswordlessOffRule(for user: String) -> PowerCommandResult {
        ruleInstalled = true
        return .success
    }
}

private final class MemoryOwnershipStore: OwnershipStore {
    var marker: OwnershipMarker?
    func load() throws -> OwnershipMarker? { marker }
    func save(_ marker: OwnershipMarker) throws { self.marker = marker }
    func clear() throws { marker = nil }
}

enum SelfTestRunner {
    @discardableResult
    static func run(write: (String) -> Void = { print($0) }) -> Bool {
        var failures: [String] = []
        func check(_ condition: @autoclosure () -> Bool, _ name: String) {
            if !condition() { failures.append(name) }
        }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var settings = AppSettings()
        settings.consecutiveSamples = 2

        let cpuFirst = SafetyEvaluator.evaluate(sample: SafetySample(cpuPercent: 90, temperatureC: 40, thermal: .nominal, batteryPercent: 80, isOnBattery: false),
                                                settings: settings, previous: SampleCounters(), timerDeadline: nil, now: now)
        let cpuSecond = SafetyEvaluator.evaluate(sample: SafetySample(cpuPercent: 90, temperatureC: 40, thermal: .nominal, batteryPercent: 80, isOnBattery: false),
                                                 settings: settings, previous: cpuFirst.counters, timerDeadline: nil, now: now)
        check(cpuFirst.cutoff == nil && cpuSecond.cutoff == .cpu, "CPU cutoff requires configured consecutive samples")

        let temperatureFirst = SafetyEvaluator.evaluate(sample: SafetySample(cpuPercent: 1, temperatureC: 90, thermal: .nominal, batteryPercent: nil, isOnBattery: nil),
                                                        settings: settings, previous: SampleCounters(), timerDeadline: nil, now: now)
        let temperatureSecond = SafetyEvaluator.evaluate(sample: SafetySample(cpuPercent: 1, temperatureC: 90, thermal: .nominal, batteryPercent: nil, isOnBattery: nil),
                                                         settings: settings, previous: temperatureFirst.counters, timerDeadline: nil, now: now)
        check(temperatureSecond.cutoff == .temperature, "temperature cutoff")
        check(SafetyEvaluator.evaluate(sample: SafetySample(cpuPercent: nil, temperatureC: nil, thermal: .serious, batteryPercent: nil, isOnBattery: nil),
                                       settings: settings, previous: SampleCounters(), timerDeadline: nil, now: now).cutoff == .thermal,
              "thermal cutoff")

        check(SafetyEvaluator.evaluate(sample: SafetySample(cpuPercent: 0, temperatureC: nil, thermal: .nominal, batteryPercent: 20, isOnBattery: true),
                                       settings: settings, previous: SampleCounters(), timerDeadline: nil, now: now).cutoff == .battery,
              "battery cutoff at configured percentage")
        check(SafetyEvaluator.evaluate(sample: SafetySample(cpuPercent: 0, temperatureC: nil, thermal: .nominal, batteryPercent: 5, isOnBattery: false),
                                       settings: settings, previous: SampleCounters(), timerDeadline: nil, now: now).cutoff == nil,
              "battery cutoff is ignored on AC")

        settings.batteryCutoffEnabled = false
        settings.turnOffWhenUnplugged = true
        check(SafetyEvaluator.evaluate(sample: SafetySample(cpuPercent: 0, temperatureC: nil, thermal: .nominal, batteryPercent: 90, isOnBattery: true),
                                       settings: settings, previous: SampleCounters(), timerDeadline: nil, now: now).cutoff == .unplugged,
              "optional unplugged cutoff")
        settings.turnOffWhenUnplugged = false
        check(SafetyEvaluator.evaluate(sample: SafetySample(cpuPercent: 0, temperatureC: nil, thermal: .nominal, batteryPercent: 90, isOnBattery: false),
                                       settings: settings, previous: SampleCounters(), timerDeadline: now.addingTimeInterval(-1), now: now).cutoff == .timer,
              "auto-off timer cutoff")

        let externalBackend = TestPowerBackend(state: true)
        let externalStore = MemoryOwnershipStore()
        let externalManager = PowerOwnershipManager(backend: externalBackend, store: externalStore, processID: 1234)
        check(externalManager.restore(for: .quit) == .notOwned && externalBackend.setCalls.isEmpty,
              "quit never disables a setting not owned by this process")
        check(externalManager.assessment(processIsAlive: { _ in true }) == .enabledBySomethingElse,
              "enabled without an owned marker is reported as external")

        let ownedBackend = TestPowerBackend(state: false)
        let ownedStore = MemoryOwnershipStore()
        let ownedManager = PowerOwnershipManager(backend: ownedBackend, store: ownedStore, processID: 4321, now: { now })
        check(ownedManager.enable() == .completed && ownedStore.marker?.pid == 4321 && ownedBackend.state == true,
              "enable records the owning process")
        check(ownedManager.restore(for: .quit) == .completed && ownedBackend.state == false && ownedStore.marker == nil,
              "quit restores owned setting")

        for trigger in [RestoreTrigger.signal, .logoutOrShutdown] {
            let backend = TestPowerBackend(state: true)
            let store = MemoryOwnershipStore()
            store.marker = OwnershipMarker(pid: 6789, startedAt: now)
            let manager = PowerOwnershipManager(backend: backend, store: store, processID: 6789)
            check(manager.restore(for: trigger) == .completed && backend.state == false,
                  "\(trigger) restores owned setting")
        }

        let staleBackend = TestPowerBackend(state: true)
        let staleStore = MemoryOwnershipStore()
        let staleMarker = OwnershipMarker(pid: Int32.max, startedAt: now.addingTimeInterval(-60))
        staleStore.marker = staleMarker
        let staleManager = PowerOwnershipManager(backend: staleBackend, store: staleStore, processID: 2468, now: { now })
        check(staleManager.assessment(processIsAlive: { _ in false }) == .stale(staleMarker), "dead owner marker is stale")
        check(staleManager.assessment(processIsAlive: { _ in true }) == .enabledBySomethingElse, "live marker is not adopted as stale")

        let escaped = AppleScriptEscaping.escape("quote \" slash \\ line\nnext")
        check(escaped.contains("\\\"") && escaped.contains("\\\\") && escaped.contains("\\n") && !escaped.contains("\n"),
              "AppleScript string escaping")
        check(SudoersScriptBuilder.rule(for: "testuser") == "testuser ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0",
              "sudoers rule has the exact permitted command")
        let installScript = SudoersScriptBuilder.installationScript(for: "testuser") ?? ""
        check(installScript.contains("visudo -cf \"$tmp\"") && installScript.contains("install -o root -g wheel -m 0440") &&
              installScript.contains(SudoersScriptBuilder.rule(for: "testuser") ?? "missing") &&
              SudoersScriptBuilder.installationScript(for: "bad'account") == nil,
              "sudoers script validates then installs restrictive rule")

        if failures.isEmpty {
            write("PASS: safety, ownership, escaping, sudoers generation")
            return true
        }
        for failure in failures { write("FAIL: \(failure)") }
        return false
    }
}
