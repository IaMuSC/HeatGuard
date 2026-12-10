import Foundation

/// Where the app may point a user who wants to support development.
///
/// The app itself stays free; nothing here gates a feature. The URL lives in
/// Info.plist (`HGSponsorURL`) so it can be set at release time without
/// shipping a real account in the source tree.
public enum SponsorLink {
    /// Info.plist key holding the single default sponsor destination.
    public static let plistKey = "HGSponsorURL"

    /// Optional second destination, for a platform that separates one-off
    /// support from recurring support.
    public static let alternatePlistKey = "HGSponsorAlternateURL"

    /// Values that mean "not configured yet". Ship builds keep these in
    /// Info.plist rather than leaving the key empty, so the intent is visible.
    public static let placeholderMarkers = ["SPONSOR_URL_TBD", "TODO", "FIXME", "NONE"]

    /// The bundle that plist lookups read from; overridable for tests.
    public static var bundle: Bundle = .main

    /// True when at least one sponsor destination is usable.
    public static var isAvailable: Bool { destination != nil }

    /// The single destination used by the menu item and the About button, or
    /// nil when nothing is configured.
    public static var destination: URL? {
        resolvedDestination(rawValue: bundle.infoDictionary?[plistKey] as? String)
    }

    /// The optional second destination, shown next to the first in About.
    public static var alternateDestination: URL? {
        resolvedDestination(rawValue: bundle.infoDictionary?[alternatePlistKey] as? String)
    }

    /// UI callers open these URLs with `NSWorkspace.shared.open`; this type stays
    /// Foundation-only so the no-GUI self-test can exercise the parsing rules.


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