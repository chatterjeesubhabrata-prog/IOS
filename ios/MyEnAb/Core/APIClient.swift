import Foundation

enum AppConfig {
    static let apiBase = URL(string: "https://myenab-backend-production.up.railway.app/api/")!
    static let wsBase = "wss://myenab-backend-production.up.railway.app"
    static let website = URL(string: "https://www.myenab.com")!
    static let supportEmail = "support@myenab.com"
    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?" }
    static func web(_ path: String) -> URL { URL(string: path, relativeTo: website)?.absoluteURL ?? website }
}

enum APIError: Error, LocalizedError, Equatable {
    case http(status: Int, detail: String?, details: [String])
    case network(String)
    case decoding(String)
    case sessionExpired

    var errorDescription: String? { message }

    var status: Int? { if case .http(let s, _, _) = self { return s }; return nil }

    /// Human-readable message from FastAPI's {"detail": ...} or a network failure.
    var message: String {
        switch self {
        case .http(let status, let detail, _):
            if let detail, !detail.isEmpty { return detail }
            switch status {
            case 401: return "Your session ended. Please sign in again."
            case 404: return "Not found."
            case 429: return "Too many attempts. Please wait a minute and try again."
            case 500...599: return "The server had a problem. Please try again."
            default: return "Request failed (\(status))"
            }
        case .network: return "Can't reach MyEnAb. Check your internet connection."
        case .decoding: return "MyEnAb sent something this app version doesn't understand. Please update the app."
        case .sessionExpired: return "Your session ended. Please sign in again."
        }
    }

    /// Every validation message (FastAPI 422 lists one per field).
    var allMessages: [String] {
        if case .http(_, _, let details) = self, !details.isEmpty { return details }
        return [message]
    }

    static func from(status: Int, data: Data) -> APIError {
        var detail: String? = nil
        var details: [String] = []
        if let json = JSONValue.parse(data), let d = json["detail"] {
            switch d {
            case .string(let s): detail = s
            case .array(let items):
                details = items.map { item in
                    let field = item["loc"]?.array.last?.string
                    let msg = (item["msg"]?.string ?? "").replacingOccurrences(of: "Value error, ", with: "")
                    return [field, msg].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ": ")
                }
                detail = items.first?["msg"]?.string?.replacingOccurrences(of: "Value error, ", with: "")
            default: break
            }
        }
        if status == 401 { detail = nil } // never show a raw "Token expired"
        return .http(status: status, detail: detail, details: details)
    }
}

/// Human-readable message for any error.
func errorText(_ error: Error) -> String {
    if let e = error as? APIError { return e.message }
    if error is URLError { return APIError.network("").message }
    return error.localizedDescription
}

enum JWT {
    /// Expiry from the token's payload, if it is a JWT with "exp".
    static func expiry(_ token: String) -> Date? {
        let parts = token.split(separator: ".")
        guard parts.count == 3 else { return nil }
        var b64 = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let data = Data(base64Encoded: b64), let exp = JSONValue.parse(data)?["exp"]?.double else { return nil }
        return Date(timeIntervalSince1970: exp)
    }
    static func isExpiringSoon(_ token: String, margin: TimeInterval = 120) -> Bool {
        guard let exp = expiry(token) else { return false }
        return exp.timeIntervalSinceNow < margin
    }
    static func userId(_ token: String) -> String? {
        let parts = token.split(separator: ".")
        guard parts.count == 3 else { return nil }
        var b64 = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let data = Data(base64Encoded: b64) else { return nil }
        return JSONValue.parse(data)?["user_id"]?.string
    }
}

/**
 * Single-flight login renewal. The server rotates the refresh token on every use and treats a
 * reused one as stolen, so only one renewal may run at a time; concurrent callers share it.
 */
actor Refresher {
    enum Outcome: Equatable { case ok(String), rejected, networkError }

    private let tokens: TokenStore
    private let session: URLSession
    private let base: URL
    private var inFlight: Task<Outcome, Never>?
    private(set) var renewals = 0
    var onRenewed: (@Sendable (String) -> Void)?

    init(tokens: TokenStore, session: URLSession, base: URL) {
        self.tokens = tokens
        self.session = session
        self.base = base
    }

    func setOnRenewed(_ f: @escaping @Sendable (String) -> Void) { onRenewed = f }

    func refresh(failed: String?) async -> Outcome {
        if let running = inFlight { return await running.value }
        if let current = tokens.accessToken, current != failed, !JWT.isExpiringSoon(current) {
            return .ok(current) // someone else already renewed it
        }
        let task = Task { await self.perform() }
        inFlight = task
        let result = await task.value
        inFlight = nil
        return result
    }

    private func perform() async -> Outcome {
        guard let rt = tokens.refreshToken else { return .rejected }
        renewals += 1
        var req = URLRequest(url: base.appendingPathComponent("auth/refresh"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? APIClient.encoder.encode(RefreshRequest(refreshToken: rt))
        req.timeoutInterval = 30
        do {
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(code), let parsed = try? JSONDecoder().decode(TokenResponse.self, from: data) {
                tokens.accessToken = parsed.token
                if let newRefresh = parsed.refreshToken { tokens.refreshToken = newRefresh }
                onRenewed?(parsed.token)
                return .ok(parsed.token)
            }
            if code == 400 || code == 401 || code == 422 {
                tokens.refreshToken = nil
                return .rejected
            }
            return .networkError // 429 / 5xx: try again later, never signs out
        } catch {
            return .networkError
        }
    }
}

/// HTTP client for the MyEnAb API. Adds the access token, renews it once on 401 and retries.
final class APIClient: @unchecked Sendable {
    let base: URL
    let session: URLSession
    let tokens: TokenStore
    let refresher: Refresher
    /// Called (on the main actor) when the server says the session is over.
    var onSessionExpired: (@MainActor () -> Void)?

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.keyEncodingStrategy = .convertToSnakeCase
        return e
    }()
    let decoder = JSONDecoder()

    init(base: URL = AppConfig.apiBase, session: URLSession = .shared, tokens: TokenStore) {
        self.base = base
        self.session = session
        self.tokens = tokens
        self.refresher = Refresher(tokens: tokens, session: session, base: base)
    }

    /// Request returning a decoded value.
    func send<T: Decodable>(_ method: String, _ path: String, query: [(String, String?)] = [], body: (any Encodable)? = nil, auth: Bool = true) async throws -> T {
        let data = try await raw(method, path, query: query, body: body, auth: auth)
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError.decoding(String(describing: error))
        }
    }

    /// Request whose response body is not needed.
    func call(_ method: String, _ path: String, query: [(String, String?)] = [], body: (any Encodable)? = nil, auth: Bool = true) async throws {
        _ = try await raw(method, path, query: query, body: body, auth: auth)
    }

    func raw(_ method: String, _ path: String, query: [(String, String?)] = [], body: (any Encodable)? = nil, auth: Bool = true) async throws -> Data {
        // Free-form JSON (admin settings) keeps its keys exactly; models get snake_case keys.
        let bodyData: Data? = try body.map { b in
            if let json = b as? JSONValue { return try JSONEncoder().encode(json) }
            return try Self.encoder.encode(b)
        }
        var token = auth ? tokens.accessToken : nil
        if let t = token, JWT.isExpiringSoon(t), tokens.refreshToken != nil {
            if case .ok(let renewed) = await refresher.refresh(failed: t) { token = renewed }
        }
        var (data, status) = try await perform(method, path, query, bodyData, token)
        if status == 401, auth, token != nil, !path.hasPrefix("auth/") {
            switch await refresher.refresh(failed: token) {
            case .ok(let renewed):
                (data, status) = try await perform(method, path, query, bodyData, renewed)
            case .rejected:
                if let cb = onSessionExpired { await MainActor.run { cb() } }
                throw APIError.sessionExpired
            case .networkError:
                throw APIError.network("renewal failed")
            }
        }
        guard (200..<300).contains(status) else { throw APIError.from(status: status, data: data) }
        return data
    }

    func url(_ path: String, _ query: [(String, String?)]) -> URL {
        var comps = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: true)!
        let items = query.compactMap { k, v in v.map { URLQueryItem(name: k, value: $0) } }
        if !items.isEmpty { comps.queryItems = items }
        return comps.url!
    }

    private func perform(_ method: String, _ path: String, _ query: [(String, String?)], _ body: Data?, _ token: String?) async throws -> (Data, Int) {
        var req = URLRequest(url: url(path, query))
        req.httpMethod = method
        req.timeoutInterval = 30
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        do {
            let (data, resp) = try await session.data(for: req)
            return (data, (resp as? HTTPURLResponse)?.statusCode ?? 0)
        } catch {
            throw APIError.network(error.localizedDescription)
        }
    }
}
