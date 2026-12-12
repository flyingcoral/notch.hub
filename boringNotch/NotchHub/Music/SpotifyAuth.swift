//
//  SpotifyAuth.swift
//  boringNotch
//
//  NotchHub: Spotify login with OAuth PKCE (no client secret in the app).
//  Redirect URI to register in the Spotify developer dashboard: notchhub://spotify-callback
//  The refresh token lives in the Keychain; the access token only in memory.
//

import AppKit
import AuthenticationServices
import CryptoKit
import Foundation

enum SpotifyError: LocalizedError {
    case notConnected
    case missingClientID
    case http(Int, String)

    var errorDescription: String? {
        switch self {
        case .notConnected: return "Spotify isn't connected. Open Settings → Notch Hub."
        case .missingClientID: return "Add your Spotify Client ID in Settings → Notch Hub."
        case .http(let code, let body):
            if code == 403 { return "Spotify refused this (403). Premium and the right scopes are needed." }
            if code == 429 { return "Spotify rate limit hit. Try again in a minute." }
            return "Spotify error \(code). \(body.prefix(120))"
        }
    }
}

@MainActor
final class SpotifyAuth: NSObject, ObservableObject {
    static let shared = SpotifyAuth()

    static let redirectURI = "notchhub://spotify-callback"
    static let callbackScheme = "notchhub"
    static let clientIDKey = "hub.spotify.clientID"
    private static let refreshTokenAccount = "spotify.refreshToken"
    private static let scopes = [
        "user-library-read", "user-library-modify",
        "playlist-read-private", "playlist-read-collaborative",
        "playlist-modify-public", "playlist-modify-private",
        "user-read-playback-state", "user-modify-playback-state",
    ]

    @Published private(set) var isConnected: Bool
    @Published var lastError: String?

    private var accessToken: String?
    private var expiresAt: Date = .distantPast
    private var refreshTask: Task<String, Error>?
    private var session: ASWebAuthenticationSession?
    /// The login in flight, so a callback that arrives through the URL scheme
    /// (when the browser hands notchhub:// back to macOS) can still finish it.
    private var pending: (state: String, verifier: String)?
    private let anchorProvider = SpotifyAuthAnchor()

    var clientID: String {
        (UserDefaults.standard.string(forKey: Self.clientIDKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    override init() {
        isConnected = HubKeychain.get(Self.refreshTokenAccount) != nil
        super.init()
    }

    // MARK: Login

    func connect() {
        lastError = nil
        guard !clientID.isEmpty else {
            lastError = SpotifyError.missingClientID.errorDescription
            return
        }
        let verifier = Self.randomVerifier()
        let state = UUID().uuidString
        var components = URLComponents(string: "https://accounts.spotify.com/authorize")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: Self.challenge(for: verifier)),
            URLQueryItem(name: "scope", value: Self.scopes.joined(separator: " ")),
            URLQueryItem(name: "state", value: state),
        ]
        guard let url = components.url else { return }

        pending = (state, verifier)
        let session = ASWebAuthenticationSession(url: url, callbackURLScheme: Self.callbackScheme) { [weak self] callbackURL, error in
            let cancelled = (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin
            let errorText = error?.localizedDescription
            Task { @MainActor in
                guard let self else { return }
                self.session = nil
                if let callbackURL { await self.handleCallback(callbackURL); return }
                // The browser may have handed the callback to macOS instead; handleCallback
                // will still accept it while `pending` is set.
                if cancelled { return }
                if let errorText, self.pending != nil { self.lastError = errorText }
            }
        }
        session.presentationContextProvider = anchorProvider
        self.session = session
        if !session.start() {
            lastError = "Couldn't open the Spotify login window."
        }
    }

    /// Finishes a login from `notchhub://spotify-callback?...`, whether it came back through
    /// the login sheet or through the app's URL scheme.
    func handleCallback(_ url: URL) async {
        guard url.scheme?.lowercased() == Self.callbackScheme, let pending else { return }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let code = items.first { $0.name == "code" }?.value
        let returnedState = items.first { $0.name == "state" }?.value
        let errorParam = items.first { $0.name == "error" }?.value
        self.pending = nil
        session?.cancel()
        session = nil
        if let errorParam { lastError = "Spotify login failed: \(errorParam)"; return }
        guard returnedState == pending.state, let code else {
            lastError = "Spotify login didn't return a code."
            return
        }
        await exchange(code: code, verifier: pending.verifier)
    }

    func disconnect() {
        HubKeychain.set(nil, for: Self.refreshTokenAccount)
        accessToken = nil
        expiresAt = .distantPast
        isConnected = false
    }

    // MARK: Tokens

    /// A valid access token, refreshing it when it's about to expire.
    func validAccessToken(forceRefresh: Bool = false) async throws -> String {
        if !forceRefresh, let accessToken, Date() < expiresAt.addingTimeInterval(-60) {
            return accessToken
        }
        if let refreshTask { return try await refreshTask.value }
        guard let refresh = HubKeychain.get(Self.refreshTokenAccount) else { throw SpotifyError.notConnected }
        guard !clientID.isEmpty else { throw SpotifyError.missingClientID }

        let form = ["grant_type": "refresh_token", "refresh_token": refresh, "client_id": clientID]
        let task = Task { @MainActor () throws -> String in
            let token = try await Self.tokenRequest(form)
            self.apply(token)
            return token.access_token
        }
        refreshTask = task
        defer { refreshTask = nil }
        do {
            return try await task.value
        } catch SpotifyError.http(let code, let body) where code == 400 {
            // invalid_grant: the refresh token was revoked. Ask to log in again.
            disconnect()
            throw SpotifyError.http(code, body)
        }
    }

    private func exchange(code: String, verifier: String) async {
        let form = [
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": Self.redirectURI,
            "client_id": clientID,
            "code_verifier": verifier,
        ]
        do {
            apply(try await Self.tokenRequest(form))
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func apply(_ token: TokenResponse) {
        accessToken = token.access_token
        expiresAt = Date().addingTimeInterval(TimeInterval(token.expires_in))
        if let refresh = token.refresh_token {
            HubKeychain.set(refresh, for: Self.refreshTokenAccount)
        }
        isConnected = true
        lastError = nil
    }

    private struct TokenResponse: Decodable {
        let access_token: String
        let expires_in: Int
        let refresh_token: String?
    }

    private static func tokenRequest(_ form: [String: String]) async throws -> TokenResponse {
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = formEncode(form).data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            throw SpotifyError.http(status, String(data: data, encoding: .utf8) ?? "")
        }
        return try JSONDecoder().decode(TokenResponse.self, from: data)
    }

    // MARK: PKCE helpers

    private static func formEncode(_ form: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return form.map { key, value in
            "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)"
        }.joined(separator: "&")
    }

    private static func randomVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 64)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return base64URL(Data(bytes))
    }

    private static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// Supplies a window for the login sheet. The settings window is usually the key window.
final class SpotifyAuthAnchor: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            NSApp.keyWindow ?? NSApp.windows.first { $0.isVisible } ?? NSWindow()
        }
    }
}
