// Ported from life-rebuild/health-finance HealthPanel/SIWC for the Life prototype. Keep in sync by hand.
import Foundation

nonisolated public enum SIWCError: Error, Equatable, Sendable, LocalizedError {
    // Sign-in
    case userCancelled
    case callbackTimeout
    case stateMismatch
    case authorizationDenied(error: String, description: String?)
    case missingAuthorizationCode
    case missingIssuedClientId
    case loopbackUnavailable(String)
    case presentationFailed
    case idTokenInvalid(String)
    case planUsageScopeNotGranted(granted: [String])
    // Tokens
    case tokenEndpoint(status: Int, error: String?, description: String?)
    case reauthenticationRequired(reason: String)
    case notSignedIn
    // Inference (typed, see errors-and-recovery docs)
    case usageLimitExceeded(String?)
    case usageUnavailable(String?)
    case userNotEligible(String?)
    case unsupportedCapability(String?)
    case invalidUser(String?)
    case admissionDetail(status: Int, detail: String)
    case api(status: Int?, code: String?, message: String?)
    case streamEndedWithoutCompletion
    // Plumbing
    case keychain(OSStatus)
    case network(String)
    case decoding(String)

    /// Short, non-secret machine code suitable for logs / status files.
    public var code: String {
        switch self {
        case .userCancelled: "user_cancelled"
        case .callbackTimeout: "callback_timeout"
        case .stateMismatch: "state_mismatch"
        case .authorizationDenied(let e, _): "authorization_error:\(e)"
        case .missingAuthorizationCode: "missing_code"
        case .missingIssuedClientId: "missing_issued_client_id"
        case .loopbackUnavailable: "loopback_unavailable"
        case .presentationFailed: "presentation_failed"
        case .idTokenInvalid: "id_token_invalid"
        case .planUsageScopeNotGranted: "plan_usage_scope_not_granted"
        case .tokenEndpoint(let s, let e, _): "token_endpoint_\(s):\(e ?? "unknown")"
        case .reauthenticationRequired: "reauthentication_required"
        case .notSignedIn: "not_signed_in"
        case .usageLimitExceeded: "subscription_sharing_usage_limit_exceeded"
        case .usageUnavailable: "subscription_sharing_usage_unavailable"
        case .userNotEligible: "subscription_sharing_user_not_eligible"
        case .unsupportedCapability: "subscription_sharing_unsupported_capability"
        case .invalidUser: "subscription_sharing_invalid_user"
        case .admissionDetail(let s, _): "admission_detail_\(s)"
        case .api(let s, let c, _): "api_\(s.map(String.init) ?? "stream"):\(c ?? "unknown")"
        case .streamEndedWithoutCompletion: "stream_ended_without_completion"
        case .keychain(let s): "keychain_\(s)"
        case .network: "network"
        case .decoding: "decoding"
        }
    }

    public var errorDescription: String? {
        switch self {
        case .userCancelled: "Sign-in was cancelled."
        case .callbackTimeout: "Timed out waiting for the sign-in callback."
        case .stateMismatch: "The sign-in callback did not match this attempt (state mismatch)."
        case .authorizationDenied(let e, let d): "Authorization failed: \(e)\(d.map { " – \($0)" } ?? "")"
        case .missingAuthorizationCode: "The callback did not include an authorization code."
        case .missingIssuedClientId: "The callback did not include an issued client_id."
        case .loopbackUnavailable(let m): "Could not start the local callback listener: \(m)"
        case .presentationFailed: "Could not open the sign-in browser."
        case .idTokenInvalid(let m): "ID token rejected: \(m)"
        case .planUsageScopeNotGranted: "ChatGPT plan usage was not granted (missing chatgpt.tokens.use.direct)."
        case .tokenEndpoint(let s, let e, let d): "Token endpoint error \(s): \(e ?? "?") \(d ?? "")"
        case .reauthenticationRequired(let r): "Please sign in again (\(r))."
        case .notSignedIn: "Not signed in."
        case .usageLimitExceeded(let m): "ChatGPT plan usage limit reached. Check usage in ChatGPT settings. \(m ?? "")"
        case .usageUnavailable(let m): "ChatGPT plan usage is currently unavailable. \(m ?? "")"
        case .userNotEligible(let m): "This ChatGPT account is not eligible for plan usage. \(m ?? "")"
        case .unsupportedCapability(let m): "Request uses a capability not supported with plan usage. \(m ?? "")"
        case .invalidUser(let m): "ChatGPT credentials are no longer valid. \(m ?? "")"
        case .admissionDetail(let s, let d): "Request rejected (\(s)): \(d)"
        case .api(let s, let c, let m): "API error \(s.map(String.init) ?? "-") \(c ?? ""): \(m ?? "")"
        case .streamEndedWithoutCompletion: "The response stream ended before response.completed."
        case .keychain(let s): "Keychain error \(s)."
        case .network(let m): "Network error: \(m)"
        case .decoding(let m): "Unexpected response: \(m)"
        }
    }

    /// Maps a structured API error code to a typed error.
    public static func fromAPI(status: Int?, code: String?, message: String?) -> SIWCError {
        switch code {
        case "subscription_sharing_usage_limit_exceeded": .usageLimitExceeded(message)
        case "subscription_sharing_usage_unavailable": .usageUnavailable(message)
        case "subscription_sharing_user_not_eligible": .userNotEligible(message)
        case "subscription_sharing_unsupported_capability": .unsupportedCapability(message)
        case "subscription_sharing_invalid_user": .invalidUser(message)
        default: .api(status: status, code: code, message: message)
        }
    }

    /// Decodes a non-2xx API body: `{"error":{"code","message"}}` or `{"detail":"..."}`.
    public static func fromHTTPBody(status: Int, body: Data) -> SIWCError {
        let obj = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        if let err = obj?["error"] as? [String: Any] {
            let code = (err["code"] as? String) ?? (err["type"] as? String)
            return fromAPI(status: status, code: code, message: err["message"] as? String)
        }
        if let code = obj?["code"] as? String {
            return fromAPI(status: status, code: code, message: obj?["message"] as? String)
        }
        if let detail = obj?["detail"] as? String {
            return .admissionDetail(status: status, detail: detail)
        }
        let text = String(data: body.prefix(300), encoding: .utf8) ?? ""
        return .api(status: status, code: nil, message: text)
    }
}
