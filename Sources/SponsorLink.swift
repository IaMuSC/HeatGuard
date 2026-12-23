import Foundation

/// Where the app may point a user who wants to support development.
///
/// The app itself stays free; nothing here gates a feature. The URLs live in
/// Info.plist so they can be set at release time without shipping a real
/// account in the source tree.
///
/// Two destinations are recognised:
/// - `HGSponsorURLKofi`: Ko-fi (international).
/// - `HGSponsorURLLocal`: 歐付寶 實況主 page (Taiwan).
///
/// The pre-1.1.0 keys `HGSponsorURL` and `HGSponsorAlternateURL` are still read
/// as fallbacks when the new key is absent from the bundle entirely.
public enum SponsorLink {
    public static let kofiPlistKey = "HGSponsorURLKofi"
    public static let localPlistKey = "HGSponsorURLLocal"

    /// Pre-1.1.0 keys, honoured only when the matching new key is missing.
    public static let legacyPrimaryPlistKey = "HGSponsorURL"
    public static let legacyAlternatePlistKey = "HGSponsorAlternateURL"

    /// Values that mean "not configured yet". Ship builds keep these in
    /// Info.plist rather than leaving the key empty, so the intent is visible.
    public static let placeholderMarkers = ["SPONSOR_URL_TBD", "TODO", "FIXME", "NONE"]

    /// The bundle that plist lookups read from; overridable for tests.
    public static var bundle: Bundle = .main

    /// True when at least one sponsor destination is usable.
    public static var isAvailable: Bool { kofiDestination != nil || localDestination != nil }

    /// Ko-fi destination, or nil while the value is missing or a placeholder.
    public static var kofiDestination: URL? {
        resolvedDestination(rawValue: value(forKey: kofiPlistKey, legacy: legacyPrimaryPlistKey))
    }

    /// 歐付寶 (Taiwan) destination, or nil while the value is missing or a placeholder.
    public static var localDestination: URL? {
        resolvedDestination(rawValue: value(forKey: localPlistKey, legacy: legacyAlternatePlistKey))
    }

    /// Reads the new key; falls back to the legacy key only when the new key is
    /// absent (not when it is present but a placeholder).
    static func value(forKey key: String, legacy: String) -> String? {
        let info = bundle.infoDictionary ?? [:]
        if info[key] != nil { return info[key] as? String }
        return info[legacy] as? String
    }

    /// A raw plist string becomes an openable URL only when it is non-empty, not
    /// still a placeholder marker, and uses http or https. Anything else hides
    /// the sponsor entry instead of opening a broken or unexpected scheme.
    public static func resolvedDestination(rawValue: String?) -> URL? {
        guard var raw = rawValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        let upper = raw.uppercased()
        for marker in placeholderMarkers where upper.contains(marker) { return nil }
        let schemePrefix = #"^[A-Za-z][A-Za-z0-9+.-]*:"#
        let hasScheme = raw.range(of: schemePrefix, options: .regularExpression) != nil
        if !hasScheme {
            raw = "https://" + raw
        }
        guard let url = URL(string: raw), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              url.host != nil && !url.host!.isEmpty else { return nil }
        return url
    }
}

/// 公益捐款 destination: a plain link to 芒草心慈善協會. HeatGuard does not collect
/// money, process payments or know who donates; the donation happens on that
/// organization's own site. The URL is fixed in code, not read from Info.plist.
public enum CharityLink {
    public static let url = URL(string: "https://www.homelesstaiwan.org/")!
}
