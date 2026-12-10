import Foundation

/// Verifies the shipped bundle's sponsor configuration through the exact same
/// code path the app uses, without launching or modifying the app.
/// Usage: sponsor-probe <path-to-HeatGuard.app>
let path = CommandLine.arguments[1]
guard let bundle = Bundle(path: path) else {
    print("no bundle at \(path)"); exit(2)
}
SponsorLink.bundle = bundle
print("HGSponsorURL raw: \(bundle.infoDictionary?[SponsorLink.plistKey] as? String ?? "<missing>")")
print("HGSponsorAlternateURL raw: \(bundle.infoDictionary?[SponsorLink.alternatePlistKey] as? String ?? "<missing>")")
print("menu item shown: \(SponsorLink.destination != nil)")
print("about button shown: \(SponsorLink.destination != nil)")
print("alternate shown: \(SponsorLink.alternateDestination != nil)")
print("destination: \(SponsorLink.destination?.absoluteString ?? "hidden")")
print("alternate: \(SponsorLink.alternateDestination?.absoluteString ?? "hidden")")
