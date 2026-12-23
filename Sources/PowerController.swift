import Foundation

public enum BootstrapOutcome: Equatable {
    case currentlyOwned
    case staleMarker
    case enabledBySomethingElse
    case sleepDisabled
    case unavailable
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

    /// True only when the latest power read succeeded and reports sleep prevention on.
    /// `reading` keeps the last value for diagnostics, so UI must use this instead.
    public var sleepPrevented: Bool { available && reading.sleepDisabled }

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
    /// Source of "now" for the auto-off timer and safety checks. Tests inject a fake clock.
    private let clock: () -> Date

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
    /// Set when the user turns the auto-off timer off for this session only. Cleared with the session.
    private var timerSuspended = false
    private var passwordlessOffAllowed = false
    /// Set by the app from the passwordless rule. The auto-off timer runs only while this
    /// is true, so an incomplete or unknown rule starts no countdown and asks no timer
    /// question. Safety cutoffs do not depend on it.
    private var timerRuleAllowed = false
    /// Called on the sampling path when the timer runs out. The app asks the user
    /// whether to extend; the timer itself does not turn sleep off.
    public var onTimerExpired: (() -> Void)?
    /// Bumped whenever HeatGuard itself completes a change. A power-state read
    /// that was already in flight when that happened carries a stale
    /// `SleepDisabled`, and applying it made a just-enabled session show the
    /// "off" menu-bar icon again.
    private var transitionID = 0
    /// The `SleepDisabled` value HeatGuard last confirmed through its own change.
    private var confirmedSleepDisabled: Bool?
    /// Bumped by `resetAfterSleep`. A sample started under an older epoch was taken
    /// before sleep and must not feed the cutoff counters.
    private var sampleEpoch = 0

    public init(backend: PowerBackend,
                store: OwnershipStore = OwnershipStore(),
                cpuSampler: CPUSampling? = nil,
                temperatureSampler: @escaping TemperatureSampling = MacmonTemperature.sample(completion:),
                clock: @escaping () -> Date = { Date() }) {
        self.backend = backend
        self.store = store
        self.cpuSampler = cpuSampler ?? HostCPUSampler()
        self.temperatureSampler = temperatureSampler
        self.clock = clock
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

    /// Whether the passwordless rule allows turning sleep off without a password.
    /// The app sets this from the rule state; it gates retries after a failed automatic turn-off.
    public func setPasswordlessOffAllowed(_ allowed: Bool) {
        lock.lock()
        passwordlessOffAllowed = allowed
        lock.unlock()
    }

    /// Whether the auto-off timer may run. The app sets this from the complete passwordless rule.
    public var automationAllowed: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return timerRuleAllowed
        }
        set {
            lock.lock()
            timerRuleAllowed = newValue
            lock.unlock()
        }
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
                        // The auto-off timer is a countdown, so an adopted session starts it again from now.
                        let adopted = self.store.currentRecord(enabledAt: self.clock())
                        try? self.store.save(adopted)
                        self.markOwned(true, enabledAt: adopted.enabledAt)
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
    timerSuspended = false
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

    /// Clears the cutoff counters and CPU baseline after the Mac sleeps or wakes.
    /// Pre-sleep samples cannot then count toward an immediate cutoff, and a sample
    /// still in flight from before is ignored when it lands. The caller should take
    /// a fresh sample afterwards.
    public func resetAfterSleep() {
        lock.lock()
        counters.reset()
        sampleEpoch += 1
        lock.unlock()
        cpuSampler.reset()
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
                self.verifySleepState(expected: true)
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
                self.verifySleepState(expected: false)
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

    /// Reads `pmset` back after a successful change. A mismatch means the change did
    /// not stick, so show a red warning instead of a silently wrong state.
    private func verifySleepState(expected: Bool) {
        backend.readPowerState { [weak self] reading in
            guard let self, let reading, reading.sleepDisabled != expected else { return }
            self.setWarning(L("warning.verifyMismatch"))
            self.lock.lock()
            self.level = .red
            self.lock.unlock()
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
        return L("warning.autoOffFailed") + "：" + detail + " " + L("warning.restoreNeeded")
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
        lock.lock()
        let epoch = sampleEpoch
        lock.unlock()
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
                                  epoch: epoch,
                                  completion: completion)
            }
        }
    }

    private func finishSample(reading: PowerReading,
                              owned: Bool,
                              cpuBusy: Double?,
                              temperatureC: Double?,
                              epoch: Int,
                              completion: ((CutoffDecision?) -> Void)?) {
        lock.lock()
        let predatesSleep = epoch != sampleEpoch
        lock.unlock()
        if predatesSleep {
            // Taken before a sleep/wake reset: drop it rather than count it.
            completion?(CutoffDecision(alertLevel: .normal))
            return
        }

        lock.lock()
        // After one failed automatic turn-off, no further automatic attempts while the
        // rule still lacks passwordless turn-off: each would fail the same way. Once the
        // rule allows it, the next sample retries.
        let autoOffFailed = owned && !SafetyRulePolicy.mayRetryAutoOff(pendingFailure: pendingAutoOff,
                                                                       offAllowed: passwordlessOffAllowed)
        let enabledAt = (timerSuspended || !timerRuleAllowed) ? nil : self.enabledAt
        let settings = Settings.current
        lock.unlock()

        lock.lock()
        lastCPUBusy = cpuBusy
        lastTemperatureC = temperatureC
        lock.unlock()

        let input = CutoffInput(cpuBusy: cpuBusy,
                                 temperatureC: temperatureC,
                                 thermal: reading.thermal,
                                 batteryPercent: reading.batteryPercent,
                                 onAC: reading.onAC,
                                 now: clock(),
                                 enabledAt: owned ? enabledAt : nil)
        lock.lock()
        var counters = self.counters
        let decision = SafetyPolicy.evaluate(input: input, settings: settings, counters: &counters)
        self.counters = counters
        self.level = decision.alertLevel
        lock.unlock()

        if owned, decision.reason == .timer {
            // Time is up: ask instead of turning off. The app decides, and a
            // timeout there is what turns sleep back on. Once an automatic turn-off
            // has failed, the question is not asked again on every sample; the
            // warning and the menu's restore item remain.
            if !autoOffFailed {
                onTimerExpired?()
            }
            completion?(decision)
        } else if owned, decision.shouldAutoOff, !autoOffFailed {
            disableSleep(manual: false, reason: decision.reason?.stopKey ?? "stop.other") { _ in
                completion?(decision)
            }
        } else {
            completion?(decision)
        }
    }

    /// Turns the auto-off timer off for the current session only. Sleep stays on
    /// until the user turns it off; Settings are not changed.
    public func suspendAutoOff() {
        lock.lock()
        timerSuspended = true
        lock.unlock()
        clearWarning()
    }

    public func autoOffRemainingSeconds(now: Date? = nil) -> Int? {
        lock.lock()
        let owned = owned
        let enabledAt = (timerSuspended || !timerRuleAllowed) ? nil : self.enabledAt
        lock.unlock()
        guard owned, let enabledAt else { return nil }
        return SafetyPolicy.remainingSeconds(now: now ?? clock(), enabledAt: enabledAt, settings: Settings.current)
    }

    /// Postpones the auto-off deadline by `minutes`. Remaining time is
    /// `autoOff - (now - enabledAt)`, so moving `enabledAt` forward adds exactly
    /// that many minutes to what is left. Saved in the ownership record, so it
    /// survives a relaunch. Elapsed time (`activeDurationSeconds`) is measured
    /// from the shifted start and therefore excludes the extension.
    @discardableResult
    public func extendAutoOff(minutes: Int) -> Bool {
        lock.lock()
        let owned = owned
        let start = enabledAt
        lock.unlock()
        guard owned, let start, minutes > 0 else { return false }
        let shifted = start.addingTimeInterval(Double(minutes * 60))
        do {
            try store.save(store.currentRecord(enabledAt: shifted))
        } catch {
            setWarning(L("error.timerSave", error.localizedDescription))
            return false
        }
        lock.lock()
        enabledAt = shifted
        lock.unlock()
        clearWarning()
        return true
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
