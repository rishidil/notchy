import AppKit
import CryptoKit
import Foundation
import Network

// Sign-in with Google for Google Tasks sync: OAuth 2.0 for installed apps (PKCE, loopback redirect, system browser).
// Notchy only ever asks for the Tasks scope. Tokens live in the Keychain and are never logged, never put in a URL
// and never passed as a process argument (they only travel in headers and request bodies).

/// The app's Google client, from Info.plist. With no client ID the whole Google Tasks feature stays hidden.
struct GoogleConfig: Equatable {
    var clientID: String
    /// Google requires a "secret" for Desktop clients but treats it as public, so it ships in the app.
    var clientSecret: String = ""

    var isConfigured: Bool { !clientID.isEmpty }

    static let scope = "https://www.googleapis.com/auth/tasks"
    static let authEndpoint = "https://accounts.google.com/o/oauth2/v2/auth"
    static let tokenEndpoint = "https://oauth2.googleapis.com/token"
    static let revokeEndpoint = "https://oauth2.googleapis.com/revoke"

    static let current = GoogleConfig(clientID: plist("GoogleClientID"), clientSecret: plist("GoogleClientSecret"))

    private static func plist(_ key: String) -> String {
        let raw = (Bundle.main.object(forInfoDictionaryKey: key) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // An unexpanded build variable ("$(NAME)") means nobody filled it in.
        return raw.hasPrefix("$(") ? "" : raw
    }
}

/// What can go wrong talking to Google, with a plain message for each.
enum GoogleError: Error, Equatable {
    case notSignedIn
    case cancelled
    case timedOut
    case denied
    case needsReconnect
    case offline
    case rateLimited(retryAfter: TimeInterval?)
    case notAllowed
    case listGone
    case taskGone
    case keychain
    case server
    case badResponse

    var message: String {
        switch self {
        case .notSignedIn, .needsReconnect: "Google asked you to sign in again. Open Settings → Connections → Google Tasks and click Connect."
        case .cancelled: "Sign-in was cancelled."
        case .timedOut: "Sign-in took too long. Click Connect to try again."
        case .denied: "Google Tasks wasn't allowed. Click Connect and tick the box to let Notchy see your tasks."
        case .offline: "Couldn't reach Google. Notchy will try again."
        case .rateLimited: "Google is busy right now. Notchy will try again."
        case .notAllowed: "Google didn't allow that. Disconnect and connect again in Settings → Connections → Google Tasks."
        case .listGone: "That Google Tasks list is gone. Pick another one in Settings → Connections → Google Tasks."
        case .keychain: "Notchy couldn't save your Google sign-in in your keychain. Try connecting again."
        case .server, .badResponse, .taskGone: "Google had a problem. Notchy will try again."
        }
    }

    /// Worth retrying later without the user doing anything.
    var isTemporary: Bool {
        switch self {
        case .offline, .rateLimited, .server, .badResponse, .taskGone: true
        default: false
        }
    }
}

// MARK: - PKCE

enum PKCE {
    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func randomString(bytes: Int = 32) -> String {
        var data = Data(count: bytes)
        let status = data.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, bytes, $0.baseAddress!) }
        precondition(status == errSecSuccess, "No secure random numbers")
        return base64URL(data)
    }

    /// S256: base64url(SHA-256(verifier)).
    static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }
}

// MARK: - Tokens

struct GoogleTokens: Codable, Equatable {
    var accessToken: String
    var refreshToken: String?
    var expires: Date
}

protocol GoogleTokenStore: Sendable {
    func load() -> GoogleTokens?
    /// False if the tokens couldn't be stored (the previous ones are then still there).
    @discardableResult func save(_ tokens: GoogleTokens) -> Bool
    func clear()
}

struct KeychainTokenStore: GoogleTokenStore {
    static let account = "google-tasks-tokens"

    func load() -> GoogleTokens? {
        Keychain.read(Self.account).flatMap { try? JSONDecoder().decode(GoogleTokens.self, from: Data($0.utf8)) }
    }

    func save(_ tokens: GoogleTokens) -> Bool {
        guard let data = try? JSONEncoder().encode(tokens), let text = String(data: data, encoding: .utf8) else { return false }
        return Keychain.write(text, for: Self.account)
    }

    func clear() { Keychain.delete(Self.account) }
}

// MARK: - Loopback receiver

/// Listens once on 127.0.0.1 (this Mac only) for Google to send the browser back with the sign-in result.
final class LoopbackReceiver: @unchecked Sendable {
    enum Outcome: Equatable {
        /// Not the sign-in answer (a favicon request, a stray visit): ignored.
        case notForUs
        /// The answer carried the wrong `state`, so it didn't come from our sign-in: ignored, and we keep waiting.
        case badState
        case denied
        case code(String)
    }

    private let queue = DispatchQueue(label: "dev.notchisland.google-loopback")
    private let expectedState: String
    private var listener: NWListener?
    private var continuation: CheckedContinuation<String, Error>?
    private var result: Result<String, GoogleError>?
    private var startResumed = false

    init(state: String) { expectedState = state }

    /// Reads the first line of an HTTP request ("GET /?code=…&state=… HTTP/1.1").
    static func parse(_ request: String, expectedState: String) -> Outcome {
        let line = request.components(separatedBy: "\r\n").first ?? ""
        let parts = line.split(separator: " ")
        guard parts.count >= 2, parts[0] == "GET",
              let comps = URLComponents(string: "http://127.0.0.1" + parts[1]), comps.path == "/" || comps.path.isEmpty else { return .notForUs }
        let items = comps.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard value("code") != nil || value("error") != nil || value("state") != nil else { return .notForUs }
        guard let state = value("state"), sameSecret(state, expectedState) else { return .badState }
        if value("error") != nil { return .denied }
        guard let code = value("code"), !code.isEmpty else { return .badState }
        return .code(code)
    }

    /// Compares without stopping at the first difference: the state is a secret for the length of one sign-in.
    private static func sameSecret(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count else { return false }
        return zip(x, y).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }

    /// Starts listening on a free port and returns it.
    func start(timeout: TimeInterval = 180) async throws -> UInt16 {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: .any)
        let l = try NWListener(using: params)
        listener = l
        l.newConnectionHandler = { [weak self] connection in self?.handle(connection) }
        let port: UInt16 = try await withCheckedThrowingContinuation { cont in
            l.stateUpdateHandler = { [weak self] state in
                guard let self, !self.startResumed else { return }
                switch state {
                case .ready:
                    if let p = l.port?.rawValue { self.startResumed = true; cont.resume(returning: p) }
                case .failed, .cancelled:
                    self.startResumed = true
                    cont.resume(throwing: GoogleError.badResponse)
                default: break
                }
            }
            l.start(queue: queue)
        }
        queue.asyncAfter(deadline: .now() + timeout) { [weak self] in self?.finish(.failure(.timedOut)) }
        return port
    }

    /// Waits for the sign-in answer. Throws if it was cancelled or took too long.
    func waitForCode() async throws -> String {
        try await withCheckedThrowingContinuation { cont in
            queue.async {
                if let r = self.result { cont.resume(with: r.mapError { $0 as Error }) } else { self.continuation = cont }
            }
        }
    }

    func cancel() { queue.async { self.finish(.failure(.cancelled)) } }

    private func finish(_ r: Result<String, GoogleError>) {
        guard result == nil else { return }
        result = r
        listener?.cancel()
        listener = nil
        if let c = continuation {
            continuation = nil
            c.resume(with: r.mapError { $0 as Error })
        }
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        // A browser answers in well under a second; don't keep a stranger's silent connection open.
        queue.asyncAfter(deadline: .now() + 10) { connection.cancel() }
        read(connection, soFar: Data())
    }

    /// A TCP read can return as little as one byte, so keep reading until the first line of the request is in.
    private func read(_ connection: NWConnection, soFar: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, isComplete, error in
            guard let self else { connection.cancel(); return }
            var buffer = soFar
            if let data { buffer.append(data) }
            let haveLine = buffer.range(of: Data("\r\n".utf8)) != nil
            if !haveLine, buffer.count < 8192, !isComplete, error == nil {
                self.read(connection, soFar: buffer)
                return
            }
            self.respond(to: connection, request: String(decoding: buffer, as: UTF8.self))
        }
    }

    private func respond(to connection: NWConnection, request text: String) {
        let outcome = Self.parse(text, expectedState: expectedState)
        let page: (status: String, body: String)
        switch outcome {
        case .code: page = ("200 OK", "You're connected. You can close this tab and go back to Notchy.")
        case .denied: page = ("200 OK", "Notchy wasn't connected. You can close this tab and try again in Notchy.")
        case .badState: page = ("400 Bad Request", "This sign-in didn't start in Notchy. You can close this tab.")
        case .notForUs: page = ("404 Not Found", "Not found.")
        }
        let html = "<!doctype html><meta charset=utf-8><meta name=viewport content='width=device-width'><title>Notchy</title>"
            + "<body style='font:16px -apple-system,system-ui;text-align:center;padding:4em 1em'><p>\(page.body)</p>"
        let response = "HTTP/1.1 \(page.status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(html.utf8.count)\r\n"
            + "Cache-Control: no-store\r\nConnection: close\r\n\r\n" + html
        connection.send(content: Data(response.utf8), completion: .contentProcessed { [weak self] _ in
            connection.cancel()
            switch outcome {
            case .code(let code): self?.finish(.success(code))
            case .denied: self?.finish(.failure(.denied))
            case .badState, .notForUs: break
            }
        })
    }
}

// MARK: - Sign-in and tokens

/// Signs in, keeps the access token fresh and signs out. All Google network calls get their token from here.
actor GoogleAuth {
    let config: GoogleConfig
    private let store: GoogleTokenStore
    private let session: URLSession
    private var refreshTask: Task<String, Error>?
    private var receiver: LoopbackReceiver?
    /// Changes whenever the stored sign-in is replaced or removed, so a refresh that was already under way when that
    /// happened can't write an old result back.
    private var epoch = 0

    init(config: GoogleConfig, store: GoogleTokenStore = KeychainTokenStore(), session: URLSession = .shared) {
        self.config = config
        self.store = store
        self.session = session
    }

    var isSignedIn: Bool { store.load() != nil }

    /// The sign-in page's address. Everything in it is public (the code verifier stays here).
    static func authURL(config: GoogleConfig, redirect: String, state: String, challenge: String) -> URL {
        var c = URLComponents(string: GoogleConfig.authEndpoint)!
        c.queryItems = [
            .init(name: "client_id", value: config.clientID),
            .init(name: "redirect_uri", value: redirect),
            .init(name: "response_type", value: "code"),
            .init(name: "scope", value: GoogleConfig.scope),
            .init(name: "code_challenge", value: challenge),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "state", value: state),
            // Ask for a long-lived sign-in so Notchy can sync without asking again.
            .init(name: "access_type", value: "offline"),
            .init(name: "prompt", value: "consent"),
        ]
        return c.url!
    }

    /// Opens the browser, waits for Google to send it back, and stores the tokens.
    func signIn(open: @escaping @Sendable (URL) -> Void) async throws {
        guard config.isConfigured else { throw GoogleError.notAllowed }
        receiver?.cancel()
        let verifier = PKCE.randomString()
        let state = PKCE.randomString(bytes: 24)
        let r = LoopbackReceiver(state: state)
        receiver = r
        defer { if receiver === r { receiver = nil } } // a newer sign-in may have replaced it while this one waited
        let port = try await r.start()
        let redirect = "http://127.0.0.1:\(port)"
        open(Self.authURL(config: config, redirect: redirect, state: state, challenge: PKCE.challenge(for: verifier)))
        let code = try await r.waitForCode()
        let tokens = try await tokenRequest([
            ("grant_type", "authorization_code"), ("code", code), ("code_verifier", verifier), ("redirect_uri", redirect),
        ], previousRefresh: nil)
        guard store.save(tokens) else { throw GoogleError.keychain }
        epoch += 1
    }

    func cancelSignIn() { receiver?.cancel() }

    /// A valid access token, refreshing it first if it's about to expire.
    func accessToken() async throws -> String {
        guard let t = store.load() else { throw GoogleError.notSignedIn }
        if t.expires.timeIntervalSinceNow > 60 { return t.accessToken }
        return try await refresh()
    }

    /// Gets a new access token (also used after Google answers 401). Several callers share one request.
    func refresh() async throws -> String {
        if let refreshTask { return try await refreshTask.value }
        let startEpoch = epoch
        let task = Task { () -> String in
            guard let old = self.store.load(), let refresh = old.refreshToken else { throw GoogleError.notSignedIn }
            do {
                let tokens = try await self.tokenRequest([("grant_type", "refresh_token"), ("refresh_token", refresh)],
                                                         previousRefresh: refresh)
                // Signed out (or in again) while Google was answering: this result is stale.
                guard self.epoch == startEpoch else { throw GoogleError.notSignedIn }
                guard self.store.save(tokens) else { throw GoogleError.keychain }
                self.epoch += 1
                return tokens.accessToken
            } catch GoogleError.needsReconnect {
                if self.epoch == startEpoch {
                    self.store.clear()
                    self.epoch += 1
                }
                throw GoogleError.needsReconnect
            }
        }
        refreshTask = task
        defer { refreshTask = nil }
        return try await task.value
    }

    /// Tells Google to forget Notchy's access, then deletes the tokens from the Keychain. The tokens are deleted
    /// even if Google can't be reached.
    func signOut() async {
        cancelSignIn()
        epoch += 1
        let tokens = store.load()
        store.clear()
        guard let token = tokens?.refreshToken ?? tokens?.accessToken else { return }
        var request = URLRequest(url: URL(string: GoogleConfig.revokeEndpoint)!)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.form([("token", token)])
        _ = try? await session.data(for: request)
    }

    // MARK: Token endpoint

    private struct TokenResponse: Decodable {
        var access_token: String?
        var refresh_token: String?
        var expires_in: Double?
        var scope: String?
        var error: String?
    }

    private func tokenRequest(_ fields: [(String, String)], previousRefresh: String?) async throws -> GoogleTokens {
        var all = fields + [("client_id", config.clientID)]
        if !config.clientSecret.isEmpty { all.append(("client_secret", config.clientSecret)) }
        var request = URLRequest(url: URL(string: GoogleConfig.tokenEndpoint)!)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.form(all)
        let data: Data, status: Int
        do {
            let (d, response) = try await session.data(for: request)
            data = d
            status = (response as? HTTPURLResponse)?.statusCode ?? 0
        } catch {
            throw GoogleError.offline
        }
        let body = try? JSONDecoder().decode(TokenResponse.self, from: data)
        if status != 200 {
            // Only Google saying the grant is dead means "sign in again"; anything else keeps the saved sign-in.
            if body?.error == "invalid_grant" { throw GoogleError.needsReconnect }
            if status == 429 { throw GoogleError.rateLimited(retryAfter: nil) }
            throw status >= 500 || status == 0 ? GoogleError.server : GoogleError.notAllowed
        }
        guard let access = body?.access_token else { throw GoogleError.badResponse }
        // The person can untick the Tasks box on Google's page. Then the token is useless: don't keep it.
        if let scope = body?.scope, !scope.split(separator: " ").contains(Substring(GoogleConfig.scope)) { throw GoogleError.denied }
        return GoogleTokens(accessToken: access, refreshToken: body?.refresh_token ?? previousRefresh,
                            expires: Date().addingTimeInterval(body?.expires_in ?? 3000))
    }

    /// `application/x-www-form-urlencoded` body (so nothing secret is ever in a URL).
    static func form(_ fields: [(String, String)]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let text = fields.map { k, v in
            (k.addingPercentEncoding(withAllowedCharacters: allowed) ?? "") + "=" + (v.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
        }.joined(separator: "&")
        return Data(text.utf8)
    }
}
