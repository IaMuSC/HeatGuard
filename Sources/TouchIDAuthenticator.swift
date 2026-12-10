import Foundation
import LocalAuthentication

public enum BiometricResult: Equatable {
    case succeeded
    case cancelled
    case failed(String)
}

/// Touch ID (or the device passcode, as the fallback the policy allows) checked
/// with LocalAuthentication.
///
/// Why this exists: `do shell script ... with administrator privileges` cannot
/// be answered with a fingerprint, so a manual turn-on always fell back to the
/// administrator password. With the passwordless rule in place, turning on is a
/// local Touch ID check followed by `sudo -n`, so a fingerprint is enough.
///
/// `.deviceOwnerAuthentication` is the policy that falls back to the passcode when
/// no biometrics are enrolled, which is why it is used instead of
/// `.deviceOwnerAuthenticationWithBiometrics`.
public enum BiometricAuthenticator {
    /// True when the policy can be evaluated on this Mac. A Mac with no
    /// fingerprint sensor still evaluates the policy through the passcode.
    public static func isAvailable() -> Bool {
        var error: NSError?
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
    }

    /// Asks the user to authenticate. The completion is called on the main
    /// queue: LocalAuthentication may invoke its block from its own thread and
    /// every caller updates UI state afterwards.
    public static func authenticate(reason: String,
                                     completion: @escaping (BiometricResult) -> Void) {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            completion(.failed(L("error.touchIDUnavailable")))
            return
        }
        // `.deviceOwnerAuthentication` handles both the biometric and the
        // passcode fallback, so the user is never offered only one of them.
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { success, failure in
            DispatchQueue.main.async {
                if success {
                    completion(.succeeded)
                    return
                }
                let code = (failure as NSError?)?.code
                switch LAError.Code(rawValue: code ?? LAError.authenticationFailed.rawValue) {
                case .userCancel, .appCancel:
                    completion(.cancelled)
                case .biometryNotAvailable, .biometryNotEnrolled:
                    completion(.failed(L("error.touchIDUnavailable")))
                default:
                    let message = failure?.localizedDescription ?? L("error.touchIDFailed")
                    completion(.failed(message))
                }
            }
        }
    }
}