import Cocoa
import Darwin

if CommandLine.arguments.contains("--selftest") || CommandLine.arguments.contains("--no-gui-selftest") {
    exit(Int32(SelfTest.run()))
}

if CommandLine.arguments.contains("--sample") {
    let backend = RealPowerBackend()
    let stateRead = DispatchSemaphore(value: 0)
    var reading: PowerReading?
    backend.readPowerState {
        reading = $0
        stateRead.signal()
    }
    guard stateRead.wait(timeout: .now() + 7) == .success, let reading else {
        print("sleepDisabled=unavailable sampling=skipped")
        exit(2)
    }
    guard reading.sleepDisabled else {
        print("sleepDisabled=false sampling=skipped")
        exit(0)
    }
    let cpuSampler = HostCPUSampler()
    _ = cpuSampler.busyPercent()
    Thread.sleep(forTimeInterval: 0.5)
    let cpu = cpuSampler.busyPercent().map { String(Int($0.rounded())) } ?? "unavailable"
    let temperatureRead = DispatchSemaphore(value: 0)
    var temperatureC: Double?
    MacmonTemperature.sample {
        temperatureC = $0
        temperatureRead.signal()
    }
    _ = temperatureRead.wait(timeout: .now() + 9)
    let temperature = temperatureC.map { String(format: "%.1f", $0) } ?? "unavailable"
    let battery = reading.batteryPercent.map { String(Int($0.rounded())) } ?? "unavailable"
    let onAC = reading.onAC ? "true" : "false"
    print("sleepDisabled=true cpu=\(cpu) temperatureC=\(temperature) thermal=\(reading.thermal.rawValue) battery=\(battery) onAC=\(onAC)")
    exit(0)
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
