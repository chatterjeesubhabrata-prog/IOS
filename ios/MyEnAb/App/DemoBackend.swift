#if DEBUG
import Foundation

/// Offline sample data for UI tests and App Store screenshots (debug builds only).
/// Launch with "-demo" (signed in as an administrator) or "-demoLoggedOut".
/// Nothing here talks to the real server.
enum DemoBackend {
    @MainActor static func modelIfRequested() -> AppModel? {
        let args = ProcessInfo.processInfo.arguments
        let loggedOut = args.contains("-demoLoggedOut")
        guard args.contains("-demo") || loggedOut else { return nil }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [DemoURLProtocol.self]
        let tokens = MemoryTokenStore(access: loggedOut ? nil : "demo-token",
                                      refresh: loggedOut ? nil : "demo-refresh-token-0000000000")
        let defaults = UserDefaults(suiteName: "demo") ?? .standard
        defaults.removePersistentDomain(forName: "demo")
        return AppModel(api: APIClient(session: URLSession(configuration: config), tokens: tokens),
                        tokens: tokens, defaults: defaults, isDemo: true)
    }

    private static func ago(_ minutes: Double) -> String {
        ISO8601DateFormatter().string(from: Date().addingTimeInterval(-minutes * 60))
    }

    static let me = #"{"id":"u-me","email":"asha@example.com","name":"Asha Rao","user_type":"individual_disabled","disability_categories":["physical","sensory"],"bio":"Wheelchair user, tea lover, accessibility tester.","location":"Kolkata","is_verified":true,"is_admin":true,"auth_provider":"email"}"#

    static func respond(_ method: String, _ path: String) -> (Int, String) {
        switch (method, path) {
        case ("POST", "auth/login"): return (200, #"{"token":"demo-token","refresh_token":"demo-refresh-token-0000000000","user":"# + me + "}")
        case ("POST", "auth/refresh"): return (200, #"{"token":"demo-token","refresh_token":"demo-refresh-token-0000000000"}"#)
        case (_, "auth/me"): return (200, me)
        case (_, "notifications/unread-counts"): return (200, #"{"messages":2,"network":1,"general":3}"#)
        case (_, "connections/pending"):
            return (200, #"[{"id":"c1","sender_id":"u-2","sender_name":"Rahul Sen","receiver_id":"u-me","receiver_name":"Asha Rao","status":"pending"}]"#)
        case (_, "connections"):
            return (200, #"[{"id":"c2","sender_id":"u-me","sender_name":"Asha Rao","receiver_id":"u-3","receiver_name":"Priya Das","status":"accepted"},{"id":"c3","sender_id":"u-4","sender_name":"Meera Iyer","receiver_id":"u-me","receiver_name":"Asha Rao","status":"accepted"}]"#)
        case (_, "posts"), (_, "interactions/bookmarks"):
            return (200, """
            [{"id":"p1","author_id":"u-3","author_name":"Priya Das","created_at":"\(ago(25))","content":"<p>The new metro station has step-free access on both platforms! Lifts were working all day. #accessibility #kolkata</p>","reactions":{"like":12,"love":5},"comments_count":4,"hashtags":["accessibility","kolkata"]},
             {"id":"p2","author_id":"u-4","author_name":"Meera Iyer","created_at":"\(ago(180))","content":"<p>Looking for a sign language interpreter for a community meeting next Saturday. Any recommendations?</p>","reactions":{"insightful":3},"comments_count":2,"visibility":"connections"},
             {"id":"p3","author_id":"u-me","author_name":"Asha Rao","created_at":"\(ago(1500))","content":"<p>Sharing my checklist for accessible travel by train. Comments welcome!</p>","reactions":{"celebrate":8,"like":4},"user_reaction":"like","comments_count":6}]
            """)
        case (_, "posts/p1"):
            return (200, #"{"id":"p1","author_id":"u-3","author_name":"Priya Das","created_at":"\#(ago(25))","content":"<p>The new metro station has step-free access on both platforms! #accessibility</p>","reactions":{"like":12,"love":5},"comments_count":1}"#)
        case (_, let p) where p.hasPrefix("posts/") && p.hasSuffix("/comments"):
            return (200, #"[{"id":"cm1","author_id":"u-4","author_name":"Meera Iyer","created_at":"\#(ago(10))","content":"Great news, thank you for checking!","replies":[]}]"#)
        case (_, "messages/conversations"):
            return (200, #"[{"user_id":"u-3","user_name":"Priya Das","last_message":"See you at the workshop!","last_message_time":"\#(ago(4))","unread_count":2,"last_sender_id":"u-3"},{"user_id":"u-4","user_name":"Meera Iyer","last_message":"Thanks for the contacts","last_message_time":"\#(ago(300))","unread_count":0,"last_sender_id":"u-me","last_status":"read"}]"#)
        case (_, "messages/u-3"):
            return (200, #"[{"id":"m1","sender_id":"u-me","recipient_id":"u-3","content":"Are you going to the workshop on Saturday?","created_at":"\#(ago(30))","status":"read"},{"id":"m2","sender_id":"u-3","recipient_id":"u-me","content":"Yes! They have captions and a quiet room.","created_at":"\#(ago(6))"},{"id":"m3","sender_id":"u-3","recipient_id":"u-me","content":"See you at the workshop!","created_at":"\#(ago(4))"}]"#)
        case (_, "notifications"):
            return (200, #"[{"id":"n1","type":"reaction","category":"general","message":"Priya Das loved your post","is_read":false,"actor_name":"Priya Das","created_at":"\#(ago(12))","link":"/feeds?post=p3"},{"id":"n2","type":"connection_request","category":"network","message":"Rahul Sen wants to connect","is_read":false,"actor_name":"Rahul Sen","created_at":"\#(ago(60))","link":"/network"},{"id":"n3","type":"comment","category":"general","message":"Meera Iyer commented on your post","is_read":true,"actor_name":"Meera Iyer","created_at":"\#(ago(400))","link":"/feeds?post=p3"}]"#)
        case (_, "recommendations"):
            return (200, #"[{"id":"u-5","name":"Kabir Khan","user_type":"volunteer","location":"Delhi"},{"id":"u-6","name":"Inclusive Futures","user_type":"ngo","location":"Pune"}]"#)
        case (_, "chat-groups"):
            return (200, #"[{"id":"g1","name":"Accessible travel tips","members":[{"id":"u-me","name":"Asha Rao","is_admin":true},{"id":"u-3","name":"Priya Das"}],"admin_ids":["u-me"],"last_message":"Try the morning trains","last_sender_name":"Priya Das","last_message_time":"\#(ago(90))","unread_count":1}]"#)
        case (_, "forums"):
            return (200, #"[{"id":"f1","title":"Tips for job interviews as a deaf candidate","content":"<p>What worked for you?</p>","category":"employment","author_name":"Meera Iyer","likes":9,"comments_count":14,"created_at":"\#(ago(2000))"}]"#)
        case (_, "events"):
            return (200, #"[{"id":"e1","title":"Accessible design workshop","description":"Hands-on session.","event_type":"workshop","location":"Online","is_virtual":true,"start_date":"2027-01-10T10:00:00Z","accessibility_features":["captions","sign_language"],"organizer_name":"MyEnAb","attendees_count":42}]"#)
        case (_, "resources"):
            return (200, #"[{"id":"r1","title":"Your rights under the RPwD Act","description":"A plain-language guide.","category":"rights","author_name":"MyEnAb"}]"#)
        case (_, "providers"):
            return (200, #"[{"id":"pr1","name":"Ability Therapy Centre","description":"Physiotherapy and occupational therapy.","services":["Physiotherapy","Occupational therapy"],"location":"Kolkata","is_verified":true,"rating":4.6,"reviews_count":31}]"#)
        case (_, "user-actions/blocks"), (_, "user-actions/mutes"): return (200, "[]")
        case (_, "seo-admin/access"): return (200, #"{"is_admin":true}"#)
        case (_, "seo-admin/overview"):
            let days = (0..<30).map { #"{"day":"2026-12-\#(String(format: "%02d", $0 % 28 + 1))","count":\#(20 + ($0 * 7) % 35)}"# }.joined(separator: ",")
            return (200, #"{"users":{"total":1284,"verified":1102,"new_7_days":37,"new_30_days":164,"by_type":{"individual_disabled":702,"caregiver":231,"volunteer":180,"ngo":96,"service_provider":75}},"visits":{"site_visits_total":58210,"period_days":30,"page_views_period":11893,"page_views_by_day":[\#(days)],"top_pages":[{"path":"/","count":4120},{"path":"/disability/autism","count":1033}]}}"#)
        case (_, "seo-admin/moderation"):
            return (200, #"[{"id":"x1","kind":"forum","title":"Accessible beaches in Goa","category":"travel","author_name":"Kabir Khan","attribution":"Kabir K.","status":"pending","body":"A list of beaches with ramps and beach wheelchairs.","assessment":{"spam_score":4,"quality_score":82,"index_allowed":true,"sensitive":false,"reasons":["Original content","Helpful links"]}}]"#)
        case (_, "seo-admin/pages"): return (200, #"[{"path":"/disability/autism","title":"Autism support community","published":true,"robots_index":true,"sitemap_include":true}]"#)
        case (_, "seo-admin/link-check/latest"):
            return (200, #"{"status":"complete","finished_at":"\#(ago(120))","checked":312,"broken_count":1,"redirect_count":2,"broken":[{"url":"https://example.org/old","source":"forum f9","status":404}],"redirects":[]}"#)
        case ("POST", _), ("PUT", _), ("DELETE", _): return (200, "{}")
        default: return (200, "[]")
        }
    }
}

final class DemoURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        var path = url.path
        if path.hasPrefix("/api/") { path.removeFirst(5) }
        let (status, body) = DemoBackend.respond(request.httpMethod ?? "GET", path)
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
#endif
