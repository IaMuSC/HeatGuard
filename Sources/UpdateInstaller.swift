import Foundation
import CryptoKit

/// Downloads a HeatGuard release, checks it, and replaces the running app.
///
/// Checks, in order, before anything is replaced:
/// 1. The ZIP's SHA-256 matches the line for it in `SHA256SUMS.txt` from the same release.
/// 2. The unpacked app has bundle id `com.heatguard.app` and the expected version.
/// 3. `codesign --verify --deep --strict` passes.
///
/// The app never installs while HeatGuard holds sleep off; the caller checks that first.
public enum UpdateInstaller {
    public enum InstallError: Error, Equatable {
        case network
        case integrity
        case notWritable
        case replace
    }

    /// The expected SHA-256 for `fileName` from a `shasum -a 256` style listing.
    public static func expectedSHA256(sums: String, fileName: String) -> String? {
        for line in sums.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: " ", omittingEmptySubsequences: true)
            guard parts.count >= 2 else { continue }
            var name = String(parts[1])
            if name.hasPrefix("*") { name.removeFirst() }
            if name == fileName { return String(parts[0]).lowercased() }
        }
        return nil
    }

    public static func sha256Hex(of url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Downloads and verifies the release. The completion runs on the main queue and
    /// returns the unpacked, verified app in a temporary folder.
    public static func prepare(version: String, zipURL: URL, sumsURL: URL,
                               completion: @escaping (Result<URL, InstallError>) -> Void) {
        func finish(_ result: Result<URL, InstallError>) {
            DispatchQueue.main.async { completion(result) }
        }
        let work = FileManager.default.temporaryDirectory
            .appendingPathComponent("heatguard-update-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        } catch {
            finish(.failure(.network))
            return
        }
        let zipName = "HeatGuard-\(version).zip"
        let zip = work.appendingPathComponent(zipName)

        URLSession.shared.downloadTask(with: zipURL) { tmp, response, error in
            guard error == nil, let tmp, (response as? HTTPURLResponse)?.statusCode == 200,
                  (try? FileManager.default.moveItem(at: tmp, to: zip)) != nil else {
                finish(.failure(.network)); return
            }
            URLSession.shared.dataTask(with: sumsURL) { data, response, error in
                guard error == nil, let data, (response as? HTTPURLResponse)?.statusCode == 200,
                      let sums = String(data: data, encoding: .utf8) else {
                    finish(.failure(.network)); return
                }
                guard let expected = expectedSHA256(sums: sums, fileName: zipName),
                      sha256Hex(of: zip) == expected else {
                    finish(.failure(.integrity)); return
                }
                ProcessRunner.run("/usr/bin/ditto", ["-x", "-k", zip.path, work.path], timeout: 120) { result in
                    guard result?.status == 0 else { finish(.failure(.integrity)); return }
                    let app = work.appendingPathComponent("HeatGuard.app")
                    guard let info = Bundle(url: app)?.infoDictionary,
                          info["CFBundleIdentifier"] as? String == "com.heatguard.app",
                          info["CFBundleShortVersionString"] as? String == version else {
                        finish(.failure(.integrity)); return
                    }
                    ProcessRunner.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path],
                                      timeout: 60) { signature in
                        guard signature?.status == 0 else { finish(.failure(.integrity)); return }
                        finish(.success(app))
                    }
                }
            }.resume()
        }.resume()
    }

    /// Puts `newApp` in place of `current`. The old app is kept until the new one is
    /// in place, and moved back if that step fails.
    public static func replace(with newApp: URL, current: URL = Bundle.main.bundleURL) throws {
        let parent = current.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: parent.path) else { throw InstallError.notWritable }
        let staged = parent.appendingPathComponent(".HeatGuard-staged-\(UUID().uuidString).app")
        let backup = parent.appendingPathComponent(".HeatGuard-old-\(UUID().uuidString).app")
        // ditto keeps the signature and extended attributes of the bundle intact.
        let copy = Process()
        copy.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        copy.arguments = [newApp.path, staged.path]
        do {
            try copy.run()
            copy.waitUntilExit()
        } catch {
            throw InstallError.replace
        }
        guard copy.terminationStatus == 0 else {
            try? FileManager.default.removeItem(at: staged)
            throw InstallError.replace
        }
        do {
            try FileManager.default.moveItem(at: current, to: backup)
        } catch {
            try? FileManager.default.removeItem(at: staged)
            throw InstallError.replace
        }
        do {
            try FileManager.default.moveItem(at: staged, to: current)
        } catch {
            try? FileManager.default.moveItem(at: backup, to: current)
            throw InstallError.replace
        }
        try? FileManager.default.removeItem(at: backup)
    }

    /// Starts a new copy of the app after a short delay, so this process can quit first.
    public static func relaunch(_ app: URL) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "sleep 2; /usr/bin/open \"$0\"", app.path]
        try? process.run()
    }
}
