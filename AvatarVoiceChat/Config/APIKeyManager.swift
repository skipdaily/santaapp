import Foundation
import Security

// MARK: - Ephemeral Token

/// Short-lived token used to authenticate the WebRTC session with OpenAI.
struct EphemeralToken {
    let token: String
    let expiresAt: Date

    var isExpired: Bool { Date() >= expiresAt }
}

// MARK: - Errors

enum APIKeyError: LocalizedError {
    case noAPIKeyStored
    case keychainWriteFailed(OSStatus)
    case invalidResponse
    case serverError(Int, String)

    var errorDescription: String? {
        switch self {
        case .noAPIKeyStored:
            return "No API key found. Please add your OpenAI API key in Settings."
        case .keychainWriteFailed(let status):
            return "Failed to save API key (Keychain error \(status))."
        case .invalidResponse:
            return "Invalid response from authentication server."
        case .serverError(let code, let message):
            return "Server error (\(code)): \(message)"
        }
    }
}

// MARK: - API Key Manager

/// Manages API key storage (Keychain) and ephemeral token creation.
///
/// Two modes:
/// 1. **Development** – API key stored locally in Keychain. The app creates an
///    ephemeral key directly via the OpenAI REST API.
/// 2. **Production** – The app calls your backend at `POST /session`, which
///    mints an ephemeral key server-side and returns it. The raw API key
///    never leaves your server.
final class APIKeyManager: @unchecked Sendable {
    static let shared = APIKeyManager()

    private let keychainAccount = "com.avatarvoicechat.openai-api-key"

    // MARK: - Keychain Operations

    func storeAPIKey(_ key: String) throws {
        let data = Data(key.utf8)

        // Remove any existing value first.
        let deleteQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: keychainAccount
        ]
        SecItemDelete(deleteQuery as CFDictionary)

        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: keychainAccount,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]

        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw APIKeyError.keychainWriteFailed(status)
        }
    }

    func retrieveAPIKey() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        guard status == errSecSuccess,
              let data = result as? Data,
              let key = String(data: data, encoding: .utf8) else {
            return nil
        }
        return key
    }

    func deleteAPIKey() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: keychainAccount
        ]
        SecItemDelete(query as CFDictionary)
    }

    var hasStoredKey: Bool {
        retrieveAPIKey() != nil
    }

    // MARK: - Development: Direct Ephemeral Key

    /// Uses the locally stored API key to mint an ephemeral session token
    /// via OpenAI's REST endpoint. **Development only** – do not ship the
    /// raw API key in a production build.
    func createEphemeralKey(model: String, voice: String) async throws -> EphemeralToken {
        guard let apiKey = retrieveAPIKey() else {
            throw APIKeyError.noAPIKeyStored
        }

        guard let url = URL(string: "https://api.openai.com/v1/realtime/sessions") else {
            throw APIKeyError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 15

        let body: [String: Any] = [
            "model": model,
            "voice": voice
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIKeyError.invalidResponse
        }
        guard httpResponse.statusCode == 200 else {
            let errorBody = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw APIKeyError.serverError(httpResponse.statusCode, errorBody)
        }

        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let clientSecret = json?["client_secret"] as? [String: Any],
              let token = clientSecret["value"] as? String,
              let expiresAt = clientSecret["expires_at"] as? TimeInterval else {
            throw APIKeyError.invalidResponse
        }

        return EphemeralToken(
            token: token,
            expiresAt: Date(timeIntervalSince1970: expiresAt)
        )
    }

    // MARK: - Production: Backend Token Exchange

    /// Fetches an ephemeral key from your own backend server.
    ///
    /// Expected contract:
    /// ```
    /// POST <backendURL>/session
    /// Body: { "model": "…", "voice": "…" }
    /// Response 200: { "ephemeral_key": "ek_…", "expires_at": 1700000000 }
    /// ```
    func fetchEphemeralKey(from backendURL: URL, model: String, voice: String) async throws -> EphemeralToken {
        let sessionURL = backendURL.appendingPathComponent("session")

        var request = URLRequest(url: sessionURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 15

        let body: [String: Any] = [
            "model": model,
            "voice": voice
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            throw APIKeyError.serverError(
                (response as? HTTPURLResponse)?.statusCode ?? 0,
                "Failed to fetch ephemeral token from backend"
            )
        }

        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let token = json?["ephemeral_key"] as? String,
              let expiresAt = json?["expires_at"] as? TimeInterval else {
            throw APIKeyError.invalidResponse
        }

        return EphemeralToken(
            token: token,
            expiresAt: Date(timeIntervalSince1970: expiresAt)
        )
    }
}
