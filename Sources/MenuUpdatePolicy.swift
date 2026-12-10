import Foundation

/// Decides how the status menu may change. Kept free of AppKit so the rule can
/// be unit-tested.
///
/// Why this exists: AppKit's menu backing table caches row spans. Inserting or
/// removing items while the menu is tracking (open) makes it ask the delegate
/// for row heights of rows that no longer line up. In 1.1.0 that raised an
/// Objective-C exception inside AppKit, which aborted the app (the status item
/// vanished). Swift cannot catch that exception, so the fix is to never make a
/// structural change to an open menu.
public enum MenuUpdatePolicy {
    public enum Action: Equatable {
        /// Remove all items and add the new ones. Only safe while the menu is closed.
        case replaceItems
        /// Change title, enabled, and state of existing items. Safe while open.
        case updateInPlace
        /// Keep the current items; apply the new set once the menu closes.
        case deferUntilClosed
    }

    /// The structural identity of one top-level item. Two items with the same key
    /// can be updated in place. Titles, enabled state, and check marks may change.
    public static func key(isSeparator: Bool, action: String?, submenuItemCount: Int?) -> String {
        if isSeparator { return "separator" }
        let base = "action:\(action ?? "none")"
        guard let submenuItemCount else { return base }
        return "\(base)|submenu:\(submenuItemCount)"
    }

    public static func decide(menuIsOpen: Bool, currentKeys: [String], newKeys: [String]) -> Action {
        guard menuIsOpen else { return .replaceItems }
        return currentKeys == newKeys ? .updateInPlace : .deferUntilClosed
    }
}
