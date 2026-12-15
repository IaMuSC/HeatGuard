import Foundation

public enum BootstrapOutcome: Equatable {
    case currentlyOwned
    case staleMarker
    case enabledBySomethingElse
    case sleepDisabled
    case unavailable
}

/// Whether auto-resume may turn sleep prevention back on after a heat or CPU
/// cutoff. Kept pure so the rule can be tested without a clock or a Mac.
public enum AutoResumePolicy {
    public static let cooldown: TimeInterval = 600

    public static func canResume(since: Date, now: Date, cpuBusy: Double?, temperatureC: Double?,
                                 thermal: ThermalSeverity, settings: AppSettings) -> Bool {
        guard now.timeIntervalSince(since) >= cooldown else { return false }
        // Heat state is required even when no temperature sensor is available.
        guard thermal <= .fair else { return false }
        let cpuCool = cpuBusy.map { $0 < Double(settings.yellowCPU) } ?? false
        let temperatureCool = temperatureC.map { $0 < Double(settings.yellowTemperature) } ?? true
        return cpuCool && temperatureCool
    }
}

public enum RestoreTrigger: CaseIterable {
    case quit
    case applicationWillTerminate
    case signal
    case logoutOrShutdown
}

public struct PowerStatus: Equatable {
    public let sleepDisabled: Bool
    public let ownsSleepDisabled: Bool
    public let available: Bool
    public let reading: PowerReading
    public let alertLevel: AlertLevel
    public let pendingAutoOff: Bool
    public let warning: String?
    public let cpuBusy: Double?
    public let temperatureC: Double?

    public init(sleepDisabled: Bool,
                ownsSleepDisabled: Bool,
                available: Bool,
                reading: PowerReading,
                alertLevel: AlertLevel,
                pendingAutoOff: Bool,
                warning: String?,
                cpuBusy: Double? = nil,
                temperatureC: Double? = nil) {
        self.sleepDisabled = sleepDisabled
        self.ownsSleepDisabled = ownsSleepDisabled
        self.available = available
        self.reading = reading
        self.alertLevel = alertLevel
        self.pendingAutoOff = pendingAutoOff
        self.warning = warning
        self.cpuBusy = cpuBusy
        self.temperatureC = temperatureC
    }
}

public final class PowerController {
    public typealias TemperatureSampling = (@escaping (Double?) -> Void) -> Void

    private let backend: PowerBackend
    private let store: OwnershipStore
    private let cpuSampler: CPUSampling
    private let temperatureSampler: TemperatureSampling
    private let lock = NSLock()
    private let displayAwake = DisplayAwake()
    /// Set when a heat or CPU cutoff turned sleep prevention off. Auto-resume waits
    /// for the cooldown and for the readings to drop below the yellow thresholds.
    private var resumeEligibleSince: Date?

    private var backingReading = PowerReading()
    private var available = false
    private var owned = false
    private var counters = SampleCounters()
    private var level = AlertLevel.normal
    private var pendingAutoOff = false
    private var warning: String?
    private var lastCPUBusy: Double?
    private var lastTemperatureC: Double?
    private var enabledAt: Date?
    /// Bumped whenever HeatGuard itself completes a change. A power-state read
    /// that was already in flight when that happened carries a stale
    /// `SleepDisabled`, and applying it made a just-enabled session show the
    /// "off" menu-bar icon again.
    private var transitionID = 0
    /// The `SleepDisabled` value HeatGuard last confirmed through its own change.
    private var confirmedSleepDisabled: Bool?

    public init(backend: PowerBackend,
                store: OwnershipStore = OwnershipStore(),
                cpuSampler: CPUSampling? = nil,
                temperatureSampler: @escaping TemperatureSampling = MacmonTemperature.sample(completion:)) {
        self.backend = backend
        self.store = store
        self.cpuSampler = cpuSampler ?? HostCPUSampler()
        self.temperatureSampler = temperatureSampler
    }

    // MARK: - State

    public var reading: PowerReading {
        lock.lock()
        let value = backingReading
        lock.unlock()
        return value
    }

    public var isAvailable: Bool {
        lock.lock()
        let value = available
        lock.unlock()
        return value
    }

    public var ownsSleepDisabled: Bool {
        lock.lock()
        let value = owned
        lock.unlock()
        return value
    }

    public var hasPendingAutoOff: Bool {
        lock.lock()
        let value = pendingAutoOff
        lock.unlock()
        return value
    }

    public var lastWarning: String? {
        lock.lock()
        let value = warning
        lock.unlock()
        return value
    }

    public func status() -> PowerStatus {
        lock.lock()
        let value = PowerStatus(sleepDisabled: backingReading.sleepDisabled,
                                ownsSleepDisabled: owned,
                                available: available,
                                reading: backingReading,
                                alertLevel: level,
                                pendingAutoOff: pendingAutoOff,
                                warning: warning,
                                cpuBusy: lastCPUBusy,
                                temperatureC: lastTemperatureC)
        lock.unlock()
        return value
    }

    private func setWarning(_ message: String?) {
        lock.lock()
        warning = message
        lock.unlock()
    }

    private func clearWarning() {
        lock.lock()
        warning = nil
        lock.unlock()
    }

    private func setAlertLevel(_ value: AlertLevel) {
        lock.lock()
        level = value
        lock.unlock()
    }

    private func resetCounters() {
        lock.lock()
        counters.reset()
        lock.unlock()
    }

    // MARK: - Launch

    public func bootstrap(completion: @escaping (BootstrapOutcome) -> Void) {
        Settings.registerDefaults()
        let marker = store.load()
        backend.readPowerState { [weak self] reading in
            guard let self else {
                completion(.unavailable)
                return
            }
            self.updateReading(reading)

            guard let reading else {
                completion(.unavailable)
                return
            }

            if let marker {
                if self.store.isCurrentProcess(marker) {
                    if reading.sleepDisabled {
                        self.markOwned(true, enabledAt: marker.enabledAt)
                        completion(.currentlyOwned)
                    } else {
                        self.clearCurrentOwnershipMarker()
                        completion(.sleepDisabled)
                    }
                    return
                }
                if self.store.isStale(marker) {
                    if reading.sleepDisabled {
                        self.markStale(marker)
                        completion(.staleMarker)
                    } else {
                        self.clearCurrentOrStaleOwnershipMarker()
                        completion(.sleepDisabled)
                    }
                    return
                }
                // A live marker from another HeatGuard process is left alone.
                self.setWarning(L("error.otherInstance"))
                completion(.enabledBySomethingElse)
                return
            }

            if reading.sleepDisabled {
                completion(.enabledBySomethingElse)
            } else {
                completion(.sleepDisabled)
            }
        }
    }

    /// Runs only while sleep prevention is off after a heat or CPU cutoff. It tries
    /// one passwordless turn-on once the cooldown has passed and the readings are
    /// below the yellow thresholds. It never asks for a password: without the
    /// complete rule the attempt fails, and the warning says so.
    private func maybeAutoResume(cpuBusy: Double?, temperatureC: Double?) {
        lock.lock()
        let since = resumeEligibleSince
        lock.unlock()
        guard let since else { return }
        let settings = Settings.current
        guard settings.autoResumeAfterCooldown,
              AutoResumePolicy.canResume(since: since, now: Date(), cpuBusy: cpuBusy,
                                         temperatureC: temperatureC, thermal: reading.thermal,
                                         settings: settings) else { return }

        // One attempt per cutoff, so a missing rule cannot cause repeated sudo calls.
        lock.lock()
        resumeEligibleSince = nil
        lock.unlock()
        enableSleep(allowPrompt: false) { [weak self] result in
            guard let self else { return }
            if case .failed = result {
                self.setWarning(L("resume.failed"))
            }
        }
    }

    private func updateReading(_ reading: PowerReading?) {
        lock.lock()
        if let reading {
            backingReading = reading
            available = true
        } else {
            available = false
        }
        lock.unlock()
        if let reading {
            // With the lid closed the display may dim as usual; it is held only while the lid is open.
            displayAwake.setActive(reading.sleepDisabled && !LidState.isClosed())
        }
    }

    private func markOwned(_ value: Bool, enabledAt: Date? = nil) {
    lock.lock()
    owned = value
    self.enabledAt = value ? enabledAt : nil
    if value {
        level = .normal
    }
    lock.unlock()
}

    // MARK: - Local transition guard

    private func markTransition(_ sleepDisabled: Bool) {
        lock.lock()
        transitionID += 1
        confirmedSleepDisabled = sleepDisabled
        lock.unlock()
    }

    private func sampleStartID() -> Int {
        lock.lock()
        let value = transitionID
        lock.unlock()
        return value
    }

    /// Drops the `SleepDisabled` value of a read that was already in flight when
    /// HeatGuard's own change completed. Every other field of that read is still
    /// current, so it is kept. The guard only covers reads that started before
    /// the change: a later read reflects external `pmset` changes as usual.
    private func readingIgnoringStaleTransition(_ reading: PowerReading,
                                                 since startID: Int) -> PowerReading {
        lock.lock()
        let changed = transitionID != startID
        let confirmed = confirmedSleepDisabled
        lock.unlock()
        guard changed, let confirmed else { return reading }
        return PowerReading(sleepDisabled: confirmed,
                            batteryPercent: reading.batteryPercent,
                            onAC: reading.onAC,
                            thermal: reading.thermal)
    }

    private func markStale(_ record: OwnershipRecord) {
        stale = record
    }

    private var stale: OwnershipRecord? {
        get { lock.lock(); let value = _stale; lock.unlock(); return value }
        set { lock.lock(); _stale = newValue; lock.unlock() }
    }

    private var _stale: OwnershipRecord?

    // MARK: - Stale marker

    public enum StaleChoice: Equatable {
        case turnOffNow
        case keepAndAdopt
        case leaveForNow
    }

    public func resolveStaleMarker(_ choice: StaleChoice, completion: @escaping (SetResult) -> Void) {
        switch choice {
        case .turnOffNow:
            let markerWasStale = stale != nil
            stale = nil
            disableSleep(manual: true) { [weak self] result in
                if case .failed = result, markerWasStale, let self {
                    // Retaining a marker means quit can try again later instead
                    // of forgetting the un-restored state.
                    let record = self.store.currentRecord()
                    try? self.store.save(record)
                    self.markOwned(true, enabledAt: record.enabledAt)
                }
                completion(result)
            }
        case .keepAndAdopt:
            guard stale != nil else {
                completion(.failed(L("error.enabledByOther")))
                return
            }
            stale = nil
            do {
                let record = store.currentRecord()
                try store.save(record)
                markOwned(true, enabledAt: record.enabledAt)
                clearWarning()
                completion(.succeeded)
            } catch {
                completion(.failed(error.localizedDescription))
            }
        case .leaveForNow:
            stale = nil
            completion(.succeeded)
        }
    }

    // MARK: - Toggles

    public func toggle(completion: @escaping (SetResult) -> Void) {
        if !available {
            completion(.failed(L("error.readState")))
            return
        }
        if reading.sleepDisabled {
            disableSleep(manual: true, completion: completion)
        } else {
            enableSleep(completion: completion)
        }
    }

    public func enableSleep(allowPrompt: Bool = true, completion: @escaping (SetResult) -> Void) {
        if !available {
            completion(.failed(L("error.readState")))
            return
        }
        lock.lock()
        resumeEligibleSince = nil
        lock.unlock()
        if reading.sleepDisabled {
            if ownsSleepDisabled {
                completion(.succeeded)
            } else {
                completion(.failed(L("error.enabledByOther")))
            }
            return
        }

        if let existing = store.load(),
           !store.isCurrentProcess(existing),
           !store.isStale(existing) {
            completion(.failed(L("error.otherInstance")))
            return
        }

        let record = store.currentRecord()
        // state.json is a tiny file, but writing it from the main thread stalled
        // the click that enables no-sleep for the duration of a disk write.
        DispatchQueue.global(qos: .utility).async {
            do {
                try self.store.save(record)
            } catch {
                DispatchQueue.main.async {
                    completion(.failed("Could not save ownership state: \(error.localizedDescription)"))
                }
                return
            }

            self.backend.setSleepDisabled(true, allowPrompt: allowPrompt) { result in
                self.finishEnable(result: result, record: record, completion: completion)
            }
        }
    }

    private func finishEnable(result: SetResult,
                              record: OwnershipRecord,
                              completion: @escaping (SetResult) -> Void) {
        switch result {
            case .succeeded:
                self.markTransition(true)
                self.updateReading(PowerReading(sleepDisabled: true,
                                                batteryPercent: self.reading.batteryPercent,
                                                onAC: self.reading.onAC,
                                                thermal: self.reading.thermal))
                self.markOwned(true, enabledAt: record.enabledAt)
                self.setWarning(nil)
                self.resetCounters()
                self.setAlertLevel(.normal)
                self.cpuSampler.reset()
                // CPU busy needs two counter readings. Take the first one now, so the
                // next poll already has a value instead of showing "—" for a full interval.
                _ = self.cpuSampler.busyPercent()
            case .cancelled, .failed(_):
                self.clearCurrentOwnershipMarker()
            }
            completion(result)
    }

    public func disableSleep(manual: Bool, reason: String? = nil, completion: @escaping (SetResult) -> Void) {
        guard available else {
            completion(.failed(L("error.readState")))
            return
        }
        guard reading.sleepDisabled else {
            clearCurrentOrStaleOwnershipMarker()
            markOwned(false)
            lock.lock()
            pendingAutoOff = false
            level = .normal
            lock.unlock()
            resetCounters()
            completion(.succeeded)
            return
        }

        guard manual || (ownsSleepDisabled && hasCurrentOwnershipMarker()) else {
            if ownsSleepDisabled {
                markOwned(false)
                setWarning(L("notice.notOwned"))
                lock.lock()
                pendingAutoOff = false
                level = .red
                lock.unlock()
            }
            completion(.failed(L("error.enabledByOther")))
            return
        }

        backend.setSleepDisabled(false, allowPrompt: manual) { [weak self] result in
            guard let self else { return }
            switch result {
            case .succeeded:
                Settings.recordStop(reason ?? (manual ? "stop.manual" : "stop.other"))
                self.markTransition(false)
                self.clearCurrentOrStaleOwnershipMarker()
                self.updateReading(PowerReading(sleepDisabled: false,
                                                batteryPercent: self.reading.batteryPercent,
                                                onAC: self.reading.onAC,
                                                thermal: self.reading.thermal))
                self.markOwned(false)
                self.resetCounters()
                self.setAlertLevel(.normal)
                self.lock.lock()
                self.pendingAutoOff = false
                self.lastCPUBusy = nil
                self.lastTemperatureC = nil
                self.lock.unlock()
                self.cpuSampler.reset()
                self.setWarning(nil)
            case .cancelled, .failed(_):
                // Keep the ownership marker so a later quit/sample retries.
                if self.ownsSleepDisabled && !manual {
                    self.lock.lock()
                    self.pendingAutoOff = true
                    self.level = .red
                    self.lock.unlock()
                    self.setWarning(Self.failedAutoOffMessage(result))
                }
            }
            completion(result)
        }
    }

    public func restoreIfOwned(for trigger: RestoreTrigger = .quit,
                               allowPrompt: Bool = true,
                               completion: @escaping (SetResult) -> Void) {
        backend.readPowerState { [weak self] reading in
            guard let self else { return }
            self.updateReading(reading)
            guard let reading else {
                completion(.failed(L("error.readState")))
                return
            }

            guard let marker = self.store.load(), self.store.isCurrentProcess(marker) else {
                if !reading.sleepDisabled {
                    self.clearCurrentOrStaleOwnershipMarker()
                }
                self.markOwned(false)
                completion(.succeeded)
                return
            }

            guard reading.sleepDisabled else {
                self.clearCurrentOwnershipMarker()
                self.markOwned(false)
                completion(.succeeded)
                return
            }

            self.markOwned(true, enabledAt: marker.enabledAt)
            self.backend.setSleepDisabled(false, allowPrompt: allowPrompt) { [weak self] result in
                guard let self else { return }
                switch result {
                case .succeeded:
                    Settings.recordStop(trigger == .logoutOrShutdown ? "stop.logout" : "stop.quit")
                    self.markTransition(false)
                    self.clearCurrentOwnershipMarker()
                    self.updateReading(PowerReading(sleepDisabled: false,
                                                    batteryPercent: self.reading.batteryPercent,
                                                    onAC: self.reading.onAC,
                                                    thermal: self.reading.thermal))
                    self.markOwned(false)
                    self.resetCounters()
                    self.setAlertLevel(.normal)
                    self.lock.lock()
                    self.pendingAutoOff = false
                    self.lock.unlock()
                    self.setWarning(nil)
                case .cancelled, .failed(_):
                    self.setWarning(L("warning.restoreFailed.body"))
                    self.setAlertLevel(.red)
                }
                completion(result)
            }
        }
    }

    private static func failedAutoOffMessage(_ result: SetResult) -> String {
        let detail: String
        if case .failed(let message) = result {
            detail = message
        } else {
            detail = L("error.cancelled")
        }
        return L("warning.autoOffFailed") + "：" + detail + " " + L("warning.autoOffFailed.retrying")
    }

    private func hasCurrentOwnershipMarker() -> Bool {
        guard let record = store.load() else { return false }
        return store.isCurrentProcess(record)
    }

    private func clearCurrentOwnershipMarker() {
        guard let record = store.load(), store.isCurrentProcess(record) else { return }
        store.clear()
    }

    private func clearCurrentOrStaleOwnershipMarker() {
        guard let record = store.load(),
              store.isCurrentProcess(record) || store.isStale(record) else { return }
        store.clear()
    }

    // MARK: - Sampling

    public func sampleNow(completion: ((CutoffDecision?) -> Void)? = nil) {
        let startID = sampleStartID()
        backend.readPowerState { [weak self] reading in
            guard let self else {
                completion?(nil)
                return
            }
            guard let rawReading = reading else {
                self.updateReading(nil)
                self.resetCounters()
                self.setAlertLevel(.red)
                self.setWarning(L("error.readState"))
                completion?(nil)
                return
            }
            // A read that started before a completed local change cannot be
            // trusted for SleepDisabled; see `markTransition`. Everything else
            // in that read is still current, and later reads (e.g. an external
            // `pmset -a disablesleep 0`) are applied normally.
            let effective = self.readingIgnoringStaleTransition(rawReading, since: startID)
            self.updateReading(effective)

            if !effective.sleepDisabled {
                self.clearCurrentOrStaleOwnershipMarker()
                self.markOwned(false)
                self.resetCounters()
                // Keep reading CPU and temperature while sleep prevention is off, so the
                // desktop capybara can show fever (or heat) as soon as it is needed.
                // No cutoff logic runs here: these readings only feed the display.
                let cpuBusy = self.cpuSampler.busyPercent()
                self.temperatureSampler { temperature in
                    self.lock.lock()
                    self.lastCPUBusy = cpuBusy
                    self.lastTemperatureC = temperature
                    self.pendingAutoOff = false
                    self.level = .normal
                    self.lock.unlock()
                    self.maybeAutoResume(cpuBusy: cpuBusy, temperatureC: temperature)
                    self.setWarning(nil)
                    completion?(CutoffDecision(alertLevel: .normal))
                }
                return
            }

            let owned = self.ownsSleepDisabled
            let cpuBusy = self.cpuSampler.busyPercent()
            self.temperatureSampler { temperature in
                self.finishSample(reading: effective,
                                  owned: owned,
                                  cpuBusy: cpuBusy,
                                  temperatureC: temperature,
                                  completion: completion)
            }
        }
    }

    private func finishSample(reading: PowerReading,
                              owned: Bool,
                              cpuBusy: Double?,
                              temperatureC: Double?,
                              completion: ((CutoffDecision?) -> Void)?) {
        lock.lock()
        let shouldRetry = pendingAutoOff && owned
        let enabledAt = self.enabledAt
        let settings = Settings.current
        lock.unlock()

        lock.lock()
        lastCPUBusy = cpuBusy
        lastTemperatureC = temperatureC
        lock.unlock()

        if shouldRetry {
            disableSleep(manual: false, reason: "stop.retry") { _ in
                completion?(CutoffDecision(alertLevel: .red))
            }
            return
        }

        let input = CutoffInput(cpuBusy: cpuBusy,
                                 temperatureC: temperatureC,
                                 thermal: reading.thermal,
                                 batteryPercent: reading.batteryPercent,
                                 onAC: reading.onAC,
                                 now: Date(),
                                 enabledAt: owned ? enabledAt : nil)
        lock.lock()
        var counters = self.counters
        let decision = SafetyPolicy.evaluate(input: input, settings: settings, counters: &counters)
        self.counters = counters
        self.level = decision.alertLevel
        lock.unlock()

        if owned, decision.shouldAutoOff {
            let heatOrLoad: Bool
            switch decision.reason {
            case .cpu?, .temperature?, .thermal?: heatOrLoad = true
            default: heatOrLoad = false
            }
            disableSleep(manual: false, reason: decision.reason?.stopKey ?? "stop.other") { result in
                if case .succeeded = result, heatOrLoad {
                    self.lock.lock()
                    self.resumeEligibleSince = Date()
                    self.lock.unlock()
                }
                completion?(decision)
            }
        } else {
            completion?(decision)
        }
    }

    public func autoOffRemainingSeconds(now: Date = Date()) -> Int? {
        lock.lock()
        let owned = owned
        let enabledAt = self.enabledAt
        lock.unlock()
        guard owned, let enabledAt else { return nil }
        return SafetyPolicy.remainingSeconds(now: now, enabledAt: enabledAt, settings: Settings.current)
    }

    public func activeDurationSeconds(now: Date = Date()) -> Int? {
        lock.lock()
        let owned = owned
        let enabledAt = self.enabledAt
        lock.unlock()
        guard owned, let enabledAt else { return nil }
        return max(0, Int(now.timeIntervalSince(enabledAt)))
    }

    @discardableResult
    public func restartAutoOffTimer() -> Bool {
        lock.lock()
        let owned = owned
        lock.unlock()
        guard owned else { return true }
        let record = store.currentRecord(enabledAt: Date())
        do {
            try store.save(record)
        } catch {
            setWarning(L("error.timerSave", error.localizedDescription))
            lock.lock()
            level = .red
            lock.unlock()
            return false
        }
        lock.lock()
        enabledAt = record.enabledAt
        lock.unlock()
        clearWarning()
        return true
    }

    public func resetAlertLevelForDisplay() {
        lock.lock()
        if level == .yellow {
            // Yellow remains until the next sample; display refresh does not
            // clear a pending red failure.
        }
        lock.unlock()
    }
}
