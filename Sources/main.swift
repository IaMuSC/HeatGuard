import Cocoa
import Darwin

if CommandLine.arguments.contains("--selftest") || CommandLine.arguments.contains("--no-gui-selftest") {
    exit(SelfTestRunner.run() ? 0 : 1)
}

if CommandLine.arguments.contains("--sample") {
    let backend = OwnershipRealPowerBackend()
    guard let enabled = backend.readSleepDisabled() else {
        print("sleepDisabled=unavailable sampling=skipped")
        exit(2)
    }
    guard enabled else {
        print("sleepDisabled=false sampling=skipped")
        exit(0)
    }
    let sample = HardwareSampler().sample()
    let cpu = sample.cpuPercent.map { String($0) } ?? "unavailable"
    let temperature = sample.temperatureC.map { String(format: "%.1f", $0) } ?? "unavailable"
    let battery = sample.batteryPercent.map { String($0) } ?? "unavailable"
    let onBattery = sample.isOnBattery.map { String($0) } ?? "unavailable"
    print("sleepDisabled=true cpu=\(cpu) temperatureC=\(temperature) thermal=\(sample.thermal) battery=\(battery) onBattery=\(onBattery)")
    exit(0)
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
