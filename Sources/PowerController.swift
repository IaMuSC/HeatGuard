import Foundation

public enum BootstrapOutcome: Equatable {
    case currentlyOwned
    case staleMarker
    case enabledBySomethingElse
    case sleepDisabled
    case unavailable
}

public struct PowerStatus: Equatable {
    public let sleepDisabled: Bool
    public let ownsSleepDisabled: Bool
    public let available: Bool
    public let reading: PowerReading
    public let alertLevel: AlertLevel
    public let pendingAutoOff: Bool
    public let warning: String?

    public init(sleepDisabled: Bool,
                ownsSleepDisabled: Bool,
                available: Bool,
                reading: PowerReading,
                alertLevel: AlertLevel,
                pendingAutoOff: Bool,
                warning: String?) {
        self.sleepDisabled = sleepDisabled
        self.ownsSleepDisabled = ownsSleepDisabled
        self.available = available
        self.reading = reading
        self.alertLevel = alertLevel
        self.pendingAutoOff = pendingAutoOff
        self.warning = warning
    }
}

public final class PowerController {
    public typealias TemperatureSampling = (@escaping (Double?) -> Void) -> Void

    private let backend: PowerBackend
    private let store: OwnershipStore
    private let cpuSampler: CPUSampling
    private let temperatureSampler: TemperatureSampling
    private let lock = NSLock()

    private var backingReading = PowerReading()
    private var available = false
    private var owned = false
    private var counters = SampleCounters()
    private var level = AlertLevel.normal
    private var pendingAutoOff = false
    private var warning: String?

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
                                warning: warning)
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
                        self.markOwned(true)
                        completion(.currentlyOwned)
                    } else {
                        self.store.clear()
                        completion(.sleepDisabled)
                    }
                    return
                }
                if self.store.isStale(marker) {
                    if reading.sleepDisabled {
                        self.markStale(marker)
                        completion(.staleMarker)
                    } else {
                        self.store.clear()
                        completion(.sleepDisabled)
                    }
                    return
                }
                // A live marker from another HeatGuard process is left alone.
                _ = reading.sleepDisabled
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
    }

    private func markOwned(_ value: Bool) {
        lock.lock()
        owned = value
        if value {
            level = .normal
        }
        lock.unlock()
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
                    self.markOwned(true)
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
                try store.save(store.currentRecord())
                markOwned(true)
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

    public func enableSleep(completion: @escaping (SetResult) -> Void) {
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

        backend.setSleepDisabled(true, allowPrompt: true) { [weak self] result in
            guard let self else { return }
            switch result {
            case .succeeded:
                // Ownership is recorded only after the backend reports success.
                let record = self.store.currentRecord()
                try? self.store.save(record)
                self.updateReading(PowerReading(sleepDisabled: true,
                                                batteryPercent: self.reading.batteryPercent,
                                                onAC: self.reading.onAC,
                                                thermal: self.reading.thermal))
                self.markOwned(true)
                self.setWarning(nil)
                self.counters.reset()
                self.level = .normal
            case .cancelled, .failed(_):
                break
            }
            completion(result)
        }
    }

    public func disableSleep(manual: Bool, completion: @escaping (SetResult) -> Void) {
        guard available, reading.sleepDisabled else {
            lock.lock()
            if reading.sleepDisabled == false, owned {
                store.clear()
                owned = false
            }
            pendingAutoOff = false
            level = .normal
            lock.unlock()
            counters.reset()
            completion(.succeeded)
            return
        }

        guard manual || ownsSleepDisabled else {
            completion(.failed(L("error.enabledByOther")))
            return
        }

        backend.setSleepDisabled(false, allowPrompt: true) { [weak self] result in
            guard let self else { return }
            switch result {
            case .succeeded:
                self.store.clear()
                self.updateReading(PowerReading(sleepDisabled: false,
                                                batteryPercent: self.reading.batteryPercent,
                                                onAC: self.reading.onAC,
                                                thermal: self.reading.thermal))
                self.markOwned(false)
                self.counters.reset()
                self.level = .normal
                self.pendingAutoOff = false
                self.setWarning(nil)
            case .cancelled, .failed(_):
                // Keep the ownership marker so a later quit/sample retries.
                if self.ownsSleepDisabled && !manual {
                    self.pendingAutoOff = true
                    self.level = .red
                    self.setWarning(Self.failedAutoOffMessage(result))
                }
            }
            completion(result)
        }
    }

    public func restoreIfOwned(allowPrompt: Bool = true, completion: @escaping (SetResult) -> Void) {
        guard available, ownsSleepDisabled, reading.sleepDisabled else {
            if !reading.sleepDisabled {
                store.clear()
                markOwned(false)
            }
            completion(.succeeded)
            return
        }

        backend.setSleepDisabled(false, allowPrompt: allowPrompt) { [weak self] result in
            guard let self else { return }
            switch result {
            case .succeeded:
                self.store.clear()
                self.updateReading(PowerReading(sleepDisabled: false,
                                                batteryPercent: self.reading.batteryPercent,
                                                onAC: self.reading.onAC,
                                                thermal: self.reading.thermal))
                self.markOwned(false)
                self.counters.reset()
                self.level = .normal
                self.pendingAutoOff = false
                self.setWarning(nil)
            case .cancelled, .failed(_):
                self.setWarning(L("warning.restoreFailed.body"))
                self.level = .red
            }
            completion(result)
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

    // MARK: - Sampling

    public func sampleNow(completion: ((CutoffDecision?) -> Void)? = nil) {
        backend.readPowerState { [weak self] reading in
            guard let self else {
                completion?(nil)
                return
            }
            self.updateReading(reading)
            guard let reading else {
                self.counters.reset()
                self.level = .red
                self.setWarning(L("error.readState"))
                completion?(nil)
                return
            }

            if !reading.sleepDisabled {
                self.store.clear()
                self.markOwned(false)
                self.counters.reset()
                self.cpuSampler.reset()
                self.level = .normal
                self.pendingAutoOff = false
                self.setWarning(nil)
                completion?(CutoffDecision(alertLevel: .normal))
                return
            }

            let owned = self.ownsSleepDisabled
            let cpuBusy = self.cpuSampler.busyPercent()
            self.temperatureSampler { temperature in
                self.finishSample(reading: reading,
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
        let enabledAt = store.load()?.enabledAt
        let settings = Settings.current
        lock.unlock()

        if shouldRetry {
            disableSleep(manual: false) { [weak self] _ in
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
            disableSleep(manual: false) { [weak self] _ in
                completion?(decision)
            }
        } else {
            completion?(decision)
        }
    }

    public func autoOffRemainingSeconds(now: Date = Date()) -> Int? {
        lock.lock()
        let owned = owned
        let enabledAt = store.load()?.enabledAt
        lock.unlock()
        guard owned, let enabledAt else { return nil }
        return SafetyPolicy.remainingSeconds(now: now, enabledAt: enabledAt, settings: Settings.current)
    }

    public func restartAutoOffTimer() {
        lock.lock()
        let owned = owned
        lock.unlock()
        guard owned else { return }
        try? store.save(store.currentRecord(enabledAt: Date()))
        clearWarning()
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