import Foundation

/// Looks for a newer release on GitHub. It only reads release metadata and opens
/// the release page in the browser when the user asks; it never downloads or
/// installs anything.
public enum UpdateChecker {
    public static let latestReleaseAPI = URL(string: "https://api.github.com/repos/IaMuSC/HeatGuard/releases/latest")!
    /// Release pages from the response are opened only when they belong to this repository.
    public static let releasePagePrefix = "https://github.com/IaMuSC/HeatGuard/releases/"
    /// Automatic checks run at most this often.
    public static let minimumInterval: TimeInterval = 24 * 60 * 60

    public enum Outcome: Equatable {
        case updateAvailable(version: String, pageURL: URL)
        case upToDate
        /// Repository private or missing (404), network down, or an unexpected reply.
        case unavailable
    }

    public static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    /// Dotted numeric version with an optional leading "v". Anything else (for
    /// example a pre-release suffix) is not comparable and returns nil.
    public static func parseVersion(_ text: String) -> [Int]? {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") { trimmed.removeFirst() }
        var numbers: [Int] = []
        for part in trimmed.split(separator: ".", omittingEmptySubsequences: false) {
            guard let value = Int(part), value >= 0 else { return nil }
            numbers.append(value)
        }
        return numbers.isEmpty ? nil : numbers
    }

    /// True only when both versions parse and `remote` is strictly higher.
    public static func isNewer(_ remote: String, than local: String) -> Bool {
        guard let remoteParts = parseVersion(remote), let localParts = parseVersion(local) else { return false }
        let count = max(remoteParts.count, localParts.count)
        for index in 0..<count {
            let r = index < remoteParts.count ? remoteParts[index] : 0
            let l = index < localParts.count ? localParts[index] : 0
            if r != l { return r > l }
        }
        return false
    }

    /// Reads the GitHub "latest release" payload. Malformed or foreign data is `.unavailable`.
    public static func outcome(fromJSON data: Data, currentVersion: String) -> Outcome {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = object["tag_name"] as? String,
              parseVersion(tag) != nil,
              let page = object["html_url"] as? String,
              page.hasPrefix(releasePagePrefix),
              let pageURL = URL(string: page) else {
            return .unavailable
        }
        guard isNewer(tag, than: currentVersion) else { return .upToDate }
        let version = tag.hasPrefix("v") || tag.hasPrefix("V") ? String(tag.dropFirst()) : tag
        return .updateAvailable(version: version, pageURL: pageURL)
    }

    /// True when no check has happened yet or the last one is at least a day old.
    public static func isDue(now: Date, lastCheck: Date?) -> Bool {
        guard let lastCheck else { return true }
        return now.timeIntervalSince(lastCheck) >= minimumInterval
    }

    /// Asks GitHub for the latest release. The completion runs on a background queue.
    public static func fetchLatest(currentVersion: String, completion: @escaping (Outcome) -> Void) {
        var request = URLRequest(url: latestReleaseAPI, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("HeatGuard-UpdateCheck", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, response, error in
            guard error == nil,
                  let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let data else {
                completion(.unavailable)
                return
            }
            completion(outcome(fromJSON: data, currentVersion: currentVersion))
        }.resume()
    }

    // MARK: - Stored state

    private static let lastCheckKey = "updateLastCheckAt"
    private static let notifiedVersionKey = "updateNotifiedVersion"

    public static var lastCheckDate: Date? {
        get {
            let seconds = Settings.defaults.double(forKey: lastCheckKey)
            return seconds > 0 ? Date(timeIntervalSince1970: seconds) : nil
        }
        set { Settings.defaults.set(newValue?.timeIntervalSince1970 ?? 0, forKey: lastCheckKey) }
    }

    /// The newest version the user was already told about, so one release notifies once.
    public static var notifiedVersion: String? {
        get { Settings.defaults.string(forKey: notifiedVersionKey) }
        set { Settings.defaults.set(newValue, forKey: notifiedVersionKey) }
    }
}
