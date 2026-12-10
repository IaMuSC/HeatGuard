import Cocoa
import Foundation

/// Measures wall-clock time from NSWorkspace.openApplication until the app
/// reports that it finished launching, then quits it again. Used the same way
/// for the baseline and the optimized build so the numbers are comparable.
let path = CommandLine.arguments[1]
let url = URL(fileURLWithPath: path)
let start = DispatchTime.now().uptimeNanoseconds
let config = NSWorkspace.OpenConfiguration()
config.activates = false
config.environment = ["HG_STARTUP_METRICS": "1"]
// The app bundle ID is identical between the installed copy and the test copy,
// so force a new instance instead of activating the already running app.
config.createsNewApplicationInstance = true

NSWorkspace.shared.openApplication(at: url, configuration: config) { app, error in
    let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000_000
    if let error {
        print("launch failed: \(error.localizedDescription)")
        exit(1)
    }
    print("startup seconds: \(String(format: "%.3f", elapsed))")
    if let app {
        app.terminate()
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { exit(0) }
}
RunLoop.main.run()
