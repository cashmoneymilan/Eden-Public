// Ported from life-rebuild/health-finance HealthPanel/SIWC for the Life prototype. Keep in sync by hand.
import Foundation

/// Static configuration for "Sign in with ChatGPT" plan-usage token sharing.
///
/// Values follow https://developers.openai.com/siwc/token-sharing-open-source/sign-in
nonisolated public struct SIWCConfig: Sendable {
    /// Consistent app name shown on the consent screen (first registration only).
    public var agentNameHint: String
    public var issuer: String = "https://auth.openai.com"
    public var authorizeEndpoint = URL(string: "https://auth.openai.com/api/accounts/authorize")!
    public var tokenEndpoint = URL(string: "https://auth.openai.com/api/accounts/oauth/token")!
    public var discoveryURL = URL(string: "https://auth.openai.com/.well-known/openid-configuration")!
    public var resource: String = "https://api.openai.com/v1"
    public var apiBaseURL = URL(string: "https://api.openai.com/v1")!
    public var scopes: [String] = ["openid", "profile", "email", "offline_access", "resource.invoke", "chatgpt.tokens.use.direct"]
    /// Client id used for the very first (dynamic) registration.
    public static let dynamicClientId = "dynamic_agent_client"
    /// Scope that must be granted for plan usage to be enabled.
    public static let planUsageScope = "chatgpt.tokens.use.direct"
    /// Loopback callback. Host must be 127.0.0.1 (not localhost); only the port may vary.
    public var callbackPath: String = "/auth/callback"
    public var preferredPort: UInt16 = 1455
    /// Keychain service namespace for all stored items.
    public var keychainService: String
    /// Refresh the access token when it expires within this window.
    public var refreshLeeway: TimeInterval = 120
    /// Give up waiting for the browser callback after this long.
    public var callbackTimeout: TimeInterval = 600
    /// Custom scheme handed to ASWebAuthenticationSession. It is never actually
    /// redirected to (the real redirect is the http loopback); see WebAuthPresenter.
    public var dummyCallbackScheme: String

    public init(agentNameHint: String, keychainService: String, dummyCallbackScheme: String = "siwc-loopback") {
        self.agentNameHint = agentNameHint
        self.keychainService = keychainService
        self.dummyCallbackScheme = dummyCallbackScheme
    }

    public var scopeString: String { scopes.joined(separator: " ") }

    public func redirectURI(port: UInt16) -> String {
        "http://127.0.0.1:\(port)\(callbackPath)"
    }
}
