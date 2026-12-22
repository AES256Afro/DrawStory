import AuthenticationServices
import DrawStoryCore
import Foundation
import Observation
import Security
import UIKit

/// Stores secrets (webhook addresses, the Bluesky app password, Google tokens) in the device keychain, never in project files.
enum Keychain {
    private static let service = "com.drawstory.accounts"

    static func read(_ key: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    /// Saves the data under the key. nil removes it. Returns false when the keychain refused.
    @discardableResult
    static func write(_ data: Data?, key: String) -> Bool {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(base as CFDictionary)
        guard let data else { return true }
        var item = base
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}

/// The services this iPad is set up to post to.
@Observable @MainActor
final class AccountsModel {
    private(set) var discordTargets: [DiscordTarget] = []
    private(set) var bluesky: BlueskyAccount?
    private(set) var googleClientID = ""
    private(set) var googleTokens: GoogleTokens?
    @ObservationIgnored private let signIn = GoogleSignIn()

    init() {
        if let data = Keychain.read("discord.targets"), let saved = try? JSONDecoder().decode([DiscordTarget].self, from: data) {
            discordTargets = saved
        }
        if let data = Keychain.read("bluesky.account") {
            bluesky = try? JSONDecoder().decode(BlueskyAccount.self, from: data)
        }
        if let data = Keychain.read("google.tokens") {
            googleTokens = try? JSONDecoder().decode(GoogleTokens.self, from: data)
        }
        googleClientID = UserDefaults.standard.string(forKey: "google.clientID") ?? ""
    }

    // MARK: Discord

    /// Adds a channel. Throws when the address is not a Discord webhook address.
    func addDiscordTarget(name: String, webhook: String, threadID: String) throws {
        guard DiscordPoster.webhookURL(from: webhook) != nil else { throw PostError.invalidWebhook }
        let label = name.trimmingCharacters(in: .whitespaces)
        discordTargets.append(DiscordTarget(name: label.isEmpty ? "Channel \(discordTargets.count + 1)" : label, webhook: webhook.trimmingCharacters(in: .whitespacesAndNewlines), threadID: threadID.trimmingCharacters(in: .whitespaces)))
        saveDiscord()
    }

    func removeDiscordTarget(_ id: UUID) {
        discordTargets.removeAll { $0.id == id }
        saveDiscord()
    }

    private func saveDiscord() {
        Keychain.write(try? JSONEncoder().encode(discordTargets), key: "discord.targets")
    }

    // MARK: Bluesky

    /// Signs in once to check the handle and app password, then keeps them.
    func saveBluesky(handle: String, appPassword: String) async throws {
        let account = BlueskyAccount(handle: handle.trimmingCharacters(in: .whitespacesAndNewlines), appPassword: appPassword.trimmingCharacters(in: .whitespacesAndNewlines))
        let confirmed = try await BlueskyPoster().checkSignIn(account)
        let saved = BlueskyAccount(handle: confirmed, appPassword: account.appPassword)
        bluesky = saved
        Keychain.write(try? JSONEncoder().encode(saved), key: "bluesky.account")
    }

    func removeBluesky() {
        bluesky = nil
        Keychain.write(nil, key: "bluesky.account")
    }

    // MARK: Google

    var googleSignedIn: Bool {
        googleTokens?.refreshToken != nil
    }

    func setGoogleClientID(_ text: String) {
        googleClientID = text.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(googleClientID, forKey: "google.clientID")
    }

    func signInToGoogle() async throws {
        let tokens = try await signIn.signIn(clientID: googleClientID)
        googleTokens = tokens
        Keychain.write(try? JSONEncoder().encode(tokens), key: "google.tokens")
    }

    func signOutOfGoogle() {
        googleTokens = nil
        Keychain.write(nil, key: "google.tokens")
    }

    /// An access token that is good for the next upload, renewed when the saved one has run out.
    func freshGoogleAccessToken() async throws -> String {
        guard let tokens = googleTokens else { throw PostError.notSignedIn(service: "YouTube") }
        if tokens.isFresh {
            return tokens.accessToken
        }
        let renewed = try await GoogleTokenClient().refresh(tokens, clientID: googleClientID)
        googleTokens = renewed
        Keychain.write(try? JSONEncoder().encode(renewed), key: "google.tokens")
        return renewed.accessToken
    }
}

/// Google's sign-in page in the system browser sheet. The password is typed there, never into this app.
@MainActor
final class GoogleSignIn: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    func signIn(clientID: String) async throws -> GoogleTokens {
        let verifier = GoogleOAuth.makeVerifier()
        let state = UUID().uuidString
        guard let scheme = GoogleOAuth.redirectScheme(clientID: clientID), let url = GoogleOAuth.authorizationURL(clientID: clientID, challenge: GoogleOAuth.challenge(for: verifier), state: state) else {
            throw PostError.badResponse(service: "Google", detail: "the client ID must end in .apps.googleusercontent.com")
        }
        let callback: URL = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { url, error in
                if let url {
                    continuation.resume(returning: url)
                } else if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                    continuation.resume(throwing: PostError.http(service: "Google", status: 0, message: "the sign-in window was closed."))
                } else {
                    continuation.resume(throwing: error ?? PostError.badResponse(service: "Google", detail: "no answer"))
                }
            }
            session.presentationContextProvider = self
            self.session = session
            if !session.start() {
                continuation.resume(throwing: PostError.badResponse(service: "Google", detail: "the sign-in window could not open"))
            }
        }
        session = nil
        let code = try GoogleOAuth.code(fromCallback: callback, expectedState: state)
        return try await GoogleTokenClient().exchange(code: code, clientID: clientID, verifier: verifier)
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? ASPresentationAnchor()
    }
}
