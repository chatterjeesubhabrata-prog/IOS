import XCTest
@testable import MyEnAb

final class ModelParsingTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    func testUserDefaultsAndAdminFlag() throws {
        XCTAssertTrue(try decode(User.self, #"{"id":"a","name":"A","is_admin":true}"#).isAdmin)
        let plain = try decode(User.self, #"{"id":"u","name":"U"}"#)
        XCTAssertFalse(plain.isAdmin)
        XCTAssertTrue(plain.onboardingComplete)
        XCTAssertEqual(plain.disabilityCategories, [])
        XCTAssertFalse(try decode(User.self, #"{"id":"u","name":"U","is_admin":null,"bio":null}"#).isAdmin)
    }

    func testPostToleratesMissingAndNullFields() throws {
        let p = try decode(Post.self, #"{"id":"p1","author_name":null,"reactions":{"like":2,"love":1},"original_post":null}"#)
        XCTAssertEqual(p.id, "p1")
        XCTAssertEqual(p.authorName, "")
        XCTAssertEqual(p.totalReactions, 3)
        XCTAssertNil(p.originalPost)
        XCTAssertEqual(p.visibility, "public")
        XCTAssertThrowsError(try decode(Post.self, #"{"content":"no id"}"#))
    }

    func testRepostKeepsOriginal() throws {
        let p = try decode(Post.self, #"{"id":"p2","is_repost":true,"original_post":{"author_name":"Priya","content":"<p>Hi</p>"}}"#)
        XCTAssertEqual(p.originalPost?["author_name"]?.string, "Priya")
    }

    func testReactionToggleMirrorsServer() {
        let p = Post(id: "p", reactions: ["like": 1])
        let liked = p.withReaction("like")
        XCTAssertEqual(liked.userReaction, "like")
        XCTAssertEqual(liked.reactions["like"], 2)
        let unliked = liked.withReaction("like")
        XCTAssertNil(unliked.userReaction)
        XCTAssertEqual(unliked.reactions["like"], 1)
        let switched = liked.withReaction("love")
        XCTAssertEqual(switched.userReaction, "love")
        XCTAssertEqual(switched.reactions, ["like": 1, "love": 1])
    }

    func testMessagesAndGroups() throws {
        let m = try decode(ChatMessage.self, #"{"id":"m","sender_id":"a","recipient_id":"b","content":"hi","reply_to":{"id":"m0","content":"q"}}"#)
        XCTAssertEqual(m.status, "sent")
        XCTAssertEqual(m.replyTo?.id, "m0")
        let g = try decode(ChatGroup.self, #"{"id":"g","name":"G","members":[{"id":"a","name":"A","is_admin":true}],"unread_count":3}"#)
        XCTAssertEqual(g.members.first?.isAdmin, true)
        XCTAssertEqual(g.unreadCount, 3)
        let counts = try decode(UnreadCounts.self, #"{"messages":2}"#)
        XCTAssertEqual(counts, UnreadCounts(messages: 2, network: 0, general: 0))
    }

    func testConnectionStatusMayBeNull() throws {
        XCTAssertNil(try decode(Connection?.self, "null"))
        let c = try decode(Connection.self, #"{"id":"c","sender_id":"me","receiver_id":"you","receiver_name":"You"}"#)
        XCTAssertEqual(c.otherId("me"), "you")
        XCTAssertEqual(c.otherName("me"), "You")
        XCTAssertEqual(c.otherName("you"), "Member")
    }

    func testRequestsUseSnakeCase() throws {
        let data = try APIClient.encoder.encode(SendMessageRequest(recipientId: "u", content: "hi", replyToId: nil))
        let json = try XCTUnwrap(JSONValue.parse(data))
        XCTAssertEqual(json["recipient_id"]?.string, "u")
        XCTAssertNil(json["reply_to_id"], "nil optionals are left out")
        let reg = try XCTUnwrap(JSONValue.parse(try APIClient.encoder.encode(RegisterRequest(
            email: "a@b.c", password: "12345678", name: "A", userType: "volunteer", organizationName: nil,
            disabilityCategories: [], location: nil, privacyConsent: true, tosConsent: true))))
        XCTAssertEqual(reg["privacy_consent"]?.bool, true)
        XCTAssertEqual(reg["user_type"]?.string, "volunteer")
        XCTAssertEqual(try XCTUnwrap(JSONValue.parse(try APIClient.encoder.encode(LoginRequest(email: "a", password: "b"))))["client"]?.string, "ios")
    }

    func testErrorMessages() {
        let validation = APIError.from(status: 422, data: Data(#"{"detail":[{"loc":["body","password"],"msg":"Value error, Password must be at least 8 characters long"}]}"#.utf8))
        XCTAssertEqual(validation.message, "Password must be at least 8 characters long")
        XCTAssertEqual(validation.allMessages, ["password: Password must be at least 8 characters long"])
        XCTAssertEqual(APIError.from(status: 400, data: Data(#"{"detail":"Email already registered"}"#.utf8)).message, "Email already registered")
        XCTAssertEqual(APIError.from(status: 401, data: Data(#"{"detail":"Token expired"}"#.utf8)).message, "Your session ended. Please sign in again.")
        XCTAssertEqual(APIError.from(status: 503, data: Data()).message, "The server had a problem. Please try again.")
    }

    func testJSONValue() {
        let v = JSONValue.parse(#"{"n":12,"f":0.5,"b":true,"s":"x","a":[1,2],"z":null}"#)
        XCTAssertEqual(v?["n"]?.int, 12)
        XCTAssertEqual(v?["n"]?.string, "12")
        XCTAssertEqual(v?["f"]?.double, 0.5)
        XCTAssertEqual(v?["b"]?.bool, true)
        XCTAssertEqual(v?["a"]?.array.count, 2)
        XCTAssertEqual(v?["z"]?.isNull, true)
        XCTAssertEqual(v?["missing"]?.int ?? 0, 0)
    }
}

final class TextTests: XCTestCase {
    func testToHTMLEscapesAndKeepsParagraphs() {
        XCTAssertEqual(RichText.toHTML("a & b\nline\n\nc<d>"), "<p>a &amp; b<br>line</p><p>c&lt;d&gt;</p>")
        XCTAssertEqual(RichText.toHTML("   "), "")
    }

    func testPlainText() {
        XCTAssertEqual(RichText.plain("<p>Hi<br>there</p><p>x &amp; y</p>"), "Hi\nthere\n\nx & y")
        XCTAssertEqual(RichText.plain("no html"), "no html")
        XCTAssertEqual(RichText.plain(nil), "")
    }

    func testHashtags() {
        XCTAssertEqual(RichText.hashtags(in: "Hello #World and #tea, not a#b or #123 #tea"), ["world", "tea"])
    }

    func testMentionsAndImages() {
        let html = #"<p>Hi <span data-type="mention" data-id="u7" data-label="Priya">@Priya</span></p><img src="https://x.org/a.png"><img src="http://insecure/b.png">"#
        XCTAssertEqual(RichText.mentions(html).map(\.id), ["u7"])
        XCTAssertEqual(RichText.images(html).map(\.absoluteString), ["https://x.org/a.png"])
    }

    func testServerTimes() throws {
        let micro = try XCTUnwrap(TimeText.parse("2026-12-13T10:00:00.123456"))
        let zulu = try XCTUnwrap(TimeText.parse("2026-12-13T10:00:00Z"))
        XCTAssertEqual(micro.timeIntervalSince(zulu), 0.123, accuracy: 0.001)
        let ist = try XCTUnwrap(TimeText.parse("2026-12-13T15:30:00+05:30"))
        XCTAssertEqual(ist, zulu)
        XCTAssertNil(TimeText.parse("yesterday"))
        XCTAssertEqual(TimeText.ago("2026-12-13T10:00:00Z", now: zulu.addingTimeInterval(7200)), "2h")
        XCTAssertEqual(TimeText.agoLong("2026-12-13T10:00:00Z", now: zulu.addingTimeInterval(60)), "1 minute ago")
    }
}

final class DeepLinkTests: XCTestCase {
    func testNotificationLinks() {
        XCTAssertEqual(DeepLinks.forLink("/feeds?post=abc-1"), DeepLink(tab: .home, route: .post("abc-1")))
        XCTAssertEqual(DeepLinks.forLink("/profile/u1?tab=posts"), DeepLink(tab: .home, route: .profile("u1")))
        XCTAssertEqual(DeepLinks.forLink("/forums/f9#c2"), DeepLink(tab: .menu, route: .forum("f9")))
        XCTAssertEqual(DeepLinks.forLink("/messages?group=g1"), DeepLink(tab: .messages, route: .group("g1")))
        XCTAssertEqual(DeepLinks.forLink("/network"), DeepLink(tab: .network, route: nil))
        XCTAssertNil(DeepLinks.forLink("/profile/../../admin"))
        XCTAssertNil(DeepLinks.forLink("/feeds?post=<script>"))
        XCTAssertNil(DeepLinks.forLink("https://evil.example/"))
    }

    func testMessageNotificationOpensChat() {
        let n = AppNotification(id: "n", type: "message", actorId: "u3", actorName: "Priya")
        XCTAssertEqual(DeepLinks.forNotification(n), DeepLink(tab: .messages, route: .chat(userId: "u3", name: "Priya")))
        XCTAssertEqual(DeepLinks.forNotification(AppNotification(id: "x", link: "javascript:alert(1)")), DeepLink(tab: .alerts, route: nil))
    }

    func testInAppLinks() {
        XCTAssertEqual(DeepLinks.forAppURL(URL(string: "myenab://hashtag/tea")!), .hashtag("tea"))
        XCTAssertEqual(DeepLinks.forAppURL(URL(string: "myenab://profile/u1")!), .profile("u1"))
        XCTAssertNil(DeepLinks.forAppURL(URL(string: "myenab://profile/a%2Fb")!))
        XCTAssertNil(DeepLinks.forAppURL(URL(string: "https://www.myenab.com")!))
    }
}
