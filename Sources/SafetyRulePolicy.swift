import Foundation

/// Decisions about the passwordless rule and the safety cutoffs. Kept free of
/// AppKit so each rule can be unit-tested.
///
/// Why this exists: safety cutoffs and automatic turn-off never ask for a
/// password. Without the rule that allows turning sleep off, they cannot finish,
/// so the user must be told before relying on them.
public enum SafetyRulePolicy {
    /// A manual turn-on warns unless the rule already allows passwordless turn-off.
    /// `nil` means the rule has not been checked yet; the caller checks first.
    public static func needsManualEnableWarning(ruleState: PasswordlessRuleState?) -> Bool {
        guard let ruleState else { return true }
        return !ruleState.allowsOff
    }

    /// A failed automatic turn-off blocks further automatic attempts, so the same
    /// failure is not repeated every sample without a password. The block lifts
    /// only when the rule now allows passwordless turn-off.
    public static func mayRetryAutoOff(pendingFailure: Bool, offAllowed: Bool) -> Bool {
        !pendingFailure || offAllowed
    }

    /// Persistent menu line: sleep is held and automatic cutoffs cannot run unattended.
    /// An unchecked rule counts as not allowed.
    public static func showsCutoffsDisabledNotice(sleepPrevented: Bool, ruleState: PasswordlessRuleState?) -> Bool {
        sleepPrevented && ruleState?.allowsOff != true
    }
}
