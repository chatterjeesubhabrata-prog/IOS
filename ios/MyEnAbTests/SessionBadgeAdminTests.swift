import XCTest
@testable import MyEnAb

/// Fake server for APIClient tests.
final class StubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) -> (Int, String))?
    private static let lock = NSLock()
    nonisolated(unsafe) private static var _refreshCalls = 0
    static var refreshCalls: Int { lock.withLock { _refreshCalls } }
    static func reset() { lock.withLock { _refreshCalls = 0 } }
    static func countRefresh() { lock.withLock { _refreshCalls += 1 } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let (status, body) = Self.handler?(request) ?? (500, "")
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}

    static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: config)
    }
}

final class SessionRefreshTests: XCTestCase {
    override func setUp() { StubURLProtocol.reset() }
    override func tearDown() { StubURLProtocol.handler = nil }

    /// The server rotates refresh tokens and treats a reused one as stolen: several requests that
    /// fail at the same time must share ONE renewal.
    func testConcurrent401sShareOneRenewal() async throws {
        let tokens = MemoryTokenStore(access: "old", refresh: "refresh-1-xxxxxxxxxxxxxxxx")
        StubURLProtocol.handler = { req in
            if req.url!.path.hasSuffix("/auth/refresh") {
                StubURLProtocol.countRefresh()
                Thread.sleep(forTimeInterval: 0.3)
                return (200, #"{"token":"new","refresh_token":"refresh-2-xxxxxxxxxxxxxxxx"}"#)
            }
            return req.value(forHTTPHeaderField: "Authorization") == "Bearer new" ? (200, "[]") : (401, #"{"detail":"Token expired"}"#)
        }
        let api = APIClient(session: StubURLProtocol.session(), tokens: tokens)
        async let a = api.feed()
        async let b = api.conversations()
        async let c = api.notifications()
        async let d = api.groups()
        _ = try await (a, b, c, d)
        XCTAssertEqual(StubURLProtocol.refreshCalls, 1)
        XCTAssertEqual(tokens.accessToken, "new")
        XCTAssertEqual(tokens.refreshToken, "refresh-2-xxxxxxxxxxxxxxxx")
    }

    @MainActor
    func testRejectedRenewalEndsSession() async {
        let tokens = MemoryTokenStore(access: "old", refresh: "refresh-1-xxxxxxxxxxxxxxxx")
        StubURLProtocol.handler = { req in
            req.url!.path.hasSuffix("/auth/refresh") ? (401, #"{"detail":"Invalid refresh token"}"#) : (401, "{}")
        }
        let api = APIClient(session: StubURLProtocol.session(), tokens: tokens)
        var expired = false
        api.onSessionExpired = { expired = true }
        do {
            _ = try await api.feed()
            XCTFail("should throw")
        } catch {
            XCTAssertEqual(error as? APIError, .sessionExpired)
        }
        XCTAssertTrue(expired)
        XCTAssertNil(tokens.refreshToken)
    }

    func testServerTroubleNeverSignsOut() async {
        let tokens = MemoryTokenStore(access: "old", refresh: "refresh-1-xxxxxxxxxxxxxxxx")
        StubURLProtocol.handler = { req in
            req.url!.path.hasSuffix("/auth/refresh") ? (503, "") : (401, "{}")
        }
        let api = APIClient(session: StubURLProtocol.session(), tokens: tokens)
        do { _ = try await api.feed(); XCTFail("should throw") } catch {
            if case .network = error as? APIError {} else { XCTFail("expected a network error, got \(error)") }
        }
        XCTAssertEqual(tokens.refreshToken, "refresh-1-xxxxxxxxxxxxxxxx", "a 503 must not throw the session away")
    }

    func testLoginDoesNotTryRenewal() async {
        let tokens = MemoryTokenStore()
        StubURLProtocol.handler = { req in
            if req.url!.path.hasSuffix("/auth/refresh") { StubURLProtocol.countRefresh() }
            return (401, #"{"detail":"Invalid email or password"}"#)
        }
        let api = APIClient(session: StubURLProtocol.session(), tokens: tokens)
        do { _ = try await api.login(email: "a@b.c", password: "wrong"); XCTFail("should throw") } catch {
            XCTAssertEqual((error as? APIError)?.status, 401)
        }
        XCTAssertEqual(StubURLProtocol.refreshCalls, 0)
    }

    func testQueryAndPaths() {
        let api = APIClient(tokens: MemoryTokenStore())
        let url = api.url("posts", [("limit", "20"), ("hashtag", nil), ("skip", "0")])
        XCTAssertEqual(url.absoluteString, "https://myenab-backend-production.up.railway.app/api/posts?limit=20&skip=0")
    }

    func testJWTExpiry() {
        // {"user_id":"u1","exp":1}
        let expired = "e30." + Data(#"{"user_id":"u1","exp":1}"#.utf8).base64EncodedString().replacingOccurrences(of: "=", with: "") + ".sig"
        XCTAssertTrue(JWT.isExpiringSoon(expired))
        XCTAssertEqual(JWT.userId(expired), "u1")
        XCTAssertFalse(JWT.isExpiringSoon("not-a-jwt"))
    }
}

final class BadgeTests: XCTestCase {
    func testIconNumberMatchesWebsiteTotal() {
        XCTAssertEqual(BadgeMath.total(UnreadCounts(messages: 2, network: 1, general: 3), pendingRequests: 4), 9)
        XCTAssertEqual(BadgeMath.total(UnreadCounts(messages: 2, network: 5, general: 3), pendingRequests: 4), 10)
        XCTAssertEqual(BadgeMath.total(UnreadCounts(), pendingRequests: 0), 0)
        XCTAssertEqual(BadgeMath.total(UnreadCounts(messages: -1, network: 0, general: 0), pendingRequests: 0), 0)
    }

    func testOnlyNewItemsAreAnnounced() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "badge-test-\(UUID().uuidString)"))
        let tracker = NewItemTracker(defaults: defaults)
        let a = AppNotification(id: "a"), b = AppNotification(id: "b"), c = AppNotification(id: "c")
        XCTAssertEqual(tracker.newItems([a, b]), [], "first run only remembers what is there")
        XCTAssertEqual(tracker.newItems([a, b, c]).map(\.id), ["c"])
        XCTAssertEqual(tracker.newItems([a, b, c]), [])
        tracker.reset()
        XCTAssertEqual(tracker.newItems([c]), [])
    }
}

final class AdminGatingTests: XCTestCase {
    func testAdminMenuOnlyForAdministrator() {
        XCTAssertFalse(MenuItem.items(for: User(id: "u", name: "Member")).contains(.admin))
        XCTAssertTrue(MenuItem.items(for: User(id: "a", name: "Admin", isAdmin: true)).contains(.admin))
        XCTAssertEqual(MenuItem.items(for: User(id: "u")).count, MenuItem.allCases.count - 1)
    }

    func testAdminFlagComesFromAuthMe() throws {
        let me = try JSONDecoder().decode(User.self, from: Data(#"{"id":"a","email":"admin@x","is_admin":true,"is_verified":true}"#.utf8))
        XCTAssertTrue(MenuItem.items(for: me).contains(.admin))
        let loginUser = try JSONDecoder().decode(LoginResponse.self, from: Data(#"{"token":"t","user":{"id":"a","email":"admin@x"}}"#.utf8)).user
        XCTAssertFalse(loginUser.isAdmin, "login's user object has no is_admin, so the app asks /auth/me")
    }

    func testSeoFormRoundTrip() {
        var f = SeoForm()
        f.path = " /disability/autism "
        f.title = "Autism"
        f.priority = "0.8"
        f.alternates = "en=/disability/autism\nhi = /hi/disability/autism\nnot a pair"
        let j = f.json()
        XCTAssertEqual(j["path"]?.string, "/disability/autism")
        XCTAssertEqual(j["description"]?.isNull, true, "empty fields go as null so the page keeps its default")
        XCTAssertEqual(j["sitemap_priority"]?.double, 0.8)
        XCTAssertEqual(j["alternates"]?["hi"]?.string, "/hi/disability/autism")
        XCTAssertEqual(j["alternates"]?.object.count, 2)
        XCTAssertEqual(SeoForm(j).title, "Autism")
    }

    func testFreeFormJSONKeepsItsKeys() async throws {
        var sentBody: Data?
        StubURLProtocol.handler = { req in
            sentBody = req.httpBodyStream.map { stream in
                stream.open(); defer { stream.close() }
                var data = Data(); var buf = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable { let n = stream.read(&buf, maxLength: buf.count); if n <= 0 { break }; data.append(buf, count: n) }
                return data
            } ?? req.httpBody
            return (200, "{}")
        }
        defer { StubURLProtocol.handler = nil }
        let api = APIClient(session: StubURLProtocol.session(), tokens: MemoryTokenStore(access: "t"))
        try await api.adminSaveSeoPage(.object(["path": .string("/a"), "alternates": .object(["en-US": .string("/a")])]))
        let sent = try XCTUnwrap(sentBody.flatMap { JSONValue.parse($0) })
        XCTAssertEqual(sent["alternates"]?["en-US"]?.string, "/a")
    }
}
