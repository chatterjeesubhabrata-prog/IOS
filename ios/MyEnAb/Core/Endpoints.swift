import Foundation

/// Endpoints from backend/app/api/v1/endpoints, all under /api (same list as the Android app).
extension APIClient {
    // MARK: auth
    func login(email: String, password: String) async throws -> LoginResponse {
        try await send("POST", "auth/login", body: LoginRequest(email: email, password: password), auth: false)
    }
    func register(_ r: RegisterRequest) async throws -> MessageResult { try await send("POST", "auth/register", body: r, auth: false) }
    func resendVerification(email: String) async throws -> MessageResult { try await send("POST", "auth/resend-verification", body: EmailBody(email: email), auth: false) }
    func forgotPassword(email: String) async throws -> MessageResult { try await send("POST", "auth/forgot-password", body: EmailBody(email: email), auth: false) }
    func me() async throws -> User { try await send("GET", "auth/me") }
    func updateMe(_ u: UserUpdate) async throws -> User { try await send("PUT", "auth/me", body: u) }
    /// Ends this device's session on the server (best effort).
    func logoutOnServer(refreshToken: String) async { try? await call("POST", "auth/logout", body: RefreshRequest(refreshToken: refreshToken), auth: false) }

    // MARK: users
    func searchUsers(_ q: String?, limit: Int = 20, skip: Int = 0) async throws -> [User] {
        try await send("GET", "users", query: [("search", q), ("limit", "\(limit)"), ("skip", "\(skip)"), ("exclude_self", "true")])
    }
    func user(_ id: String) async throws -> User { try await send("GET", "users/\(id)") }
    func relationship(_ id: String) async throws -> Relationship { try await send("GET", "users/\(id)/relationship") }
    func recommendations(limit: Int = 10) async throws -> [User] { try await send("GET", "recommendations", query: [("limit", "\(limit)")]) }

    // MARK: posts
    func feed(limit: Int = 20, skip: Int = 0, hashtag: String? = nil) async throws -> [Post] {
        try await send("GET", "posts", query: [("limit", "\(limit)"), ("skip", "\(skip)"), ("hashtag", hashtag)])
    }
    func createPost(_ r: CreatePostRequest) async throws -> Post { try await send("POST", "posts", body: r) }
    func post(_ id: String) async throws -> Post { try await send("GET", "posts/\(id)") }
    func deletePost(_ id: String) async throws { try await call("DELETE", "posts/\(id)") }
    func repost(_ id: String, commentary: String?) async throws -> Post { try await send("POST", "posts/\(id)/repost", body: RepostRequest(commentary: commentary)) }
    func comments(_ postId: String) async throws -> [Comment] { try await send("GET", "posts/\(postId)/comments") }
    func addComment(_ postId: String, _ r: CommentRequest) async throws -> Comment { try await send("POST", "posts/\(postId)/comments", body: r) }

    // MARK: interactions
    func react(_ id: String, type: String, target: String = "post") async throws {
        try await call("POST", "interactions/react/\(id)", query: [("target_type", target)], body: ReactionRequest(reactionType: type))
    }
    func bookmark(_ id: String) async throws -> Bool {
        let r: JSONValue = try await send("POST", "interactions/bookmark/\(id)")
        return r["bookmarked"]?.bool ?? false
    }
    func bookmarks() async throws -> [Post] { try await send("GET", "interactions/bookmarks") }

    // MARK: connections and follows
    func requestConnection(_ userId: String) async throws -> Connection { try await send("POST", "connections/request/\(userId)") }
    func respondConnection(_ id: String, accept: Bool) async throws { try await call("PUT", "connections/respond/\(id)", body: ConnectionAction(action: accept ? "accept" : "decline")) }
    func pendingConnections() async throws -> [Connection] { try await send("GET", "connections/pending") }
    func connections() async throws -> [Connection] { try await send("GET", "connections") }
    func connectionStatus(_ userId: String) async throws -> Connection? { try await send("GET", "connections/status/\(userId)") }
    func removeConnection(_ id: String) async throws { try await call("DELETE", "connections/\(id)") }
    func follow(_ id: String) async throws { try await call("POST", "follows/\(id)") }
    func unfollow(_ id: String) async throws { try await call("DELETE", "follows/\(id)") }

    // MARK: notifications
    func notifications(category: String? = nil, limit: Int = 50) async throws -> [AppNotification] {
        try await send("GET", "notifications", query: [("category", category), ("limit", "\(limit)")])
    }
    func unreadNotifications(limit: Int = 100) async throws -> [AppNotification] {
        try await send("GET", "notifications", query: [("unread_only", "true"), ("limit", "\(limit)")])
    }
    func unreadCounts() async throws -> UnreadCounts { try await send("GET", "notifications/unread-counts") }
    func readAll(category: String? = nil) async throws { try await call("POST", "notifications/read-all", query: [("category", category)]) }
    func markRead(_ id: String) async throws { try await call("POST", "notifications/\(id)/read") }

    // MARK: messages
    func conversations() async throws -> [Conversation] { try await send("GET", "messages/conversations") }
    func messages(with userId: String) async throws -> [ChatMessage] { try await send("GET", "messages/\(userId)") }
    func sendMessage(_ r: SendMessageRequest) async throws -> ChatMessage { try await send("POST", "messages", body: r) }

    // MARK: group chats
    func groups() async throws -> [ChatGroup] { try await send("GET", "chat-groups") }
    func group(_ id: String) async throws -> ChatGroup { try await send("GET", "chat-groups/\(id)") }
    func createGroup(_ r: GroupCreateRequest) async throws -> ChatGroup { try await send("POST", "chat-groups", body: r) }
    func renameGroup(_ id: String, name: String) async throws -> ChatGroup { try await send("PUT", "chat-groups/\(id)", body: GroupRenameRequest(name: name)) }
    func addGroupMembers(_ id: String, _ ids: [String]) async throws -> ChatGroup { try await send("POST", "chat-groups/\(id)/members", body: GroupMembersRequest(memberIds: ids)) }
    func removeGroupMember(_ id: String, _ memberId: String) async throws { try await call("DELETE", "chat-groups/\(id)/members/\(memberId)") }
    func groupMessages(_ id: String) async throws -> [GroupMessage] { try await send("GET", "chat-groups/\(id)/messages") }
    func sendGroupMessage(_ id: String, _ r: GroupMessageRequest) async throws -> GroupMessage { try await send("POST", "chat-groups/\(id)/messages", body: r) }

    // MARK: forums, events, resources, directory, contact
    func forums(category: String? = nil, search: String? = nil, limit: Int = 50) async throws -> [ForumPost] {
        try await send("GET", "forums", query: [("category", category), ("search", search), ("limit", "\(limit)")])
    }
    func forum(_ id: String) async throws -> ForumPost { try await send("GET", "forums/\(id)") }
    func createForumPost(_ r: ForumPostRequest) async throws -> ForumPost { try await send("POST", "forums", body: r) }
    func likeForum(_ id: String) async throws { try await call("POST", "forums/\(id)/like") }
    func forumComments(_ id: String) async throws -> [ForumComment] { try await send("GET", "forums/\(id)/comments") }
    func addForumComment(_ id: String, _ r: ForumCommentRequest) async throws -> ForumComment { try await send("POST", "forums/\(id)/comments", body: r) }
    func events(type: String? = nil, upcoming: Bool = true) async throws -> [EventItem] {
        try await send("GET", "events", query: [("event_type", type), ("upcoming", upcoming ? "true" : "false"), ("limit", "50")])
    }
    func createEvent(_ r: EventCreateRequest) async throws -> EventItem { try await send("POST", "events", body: r) }
    func attendEvent(_ id: String) async throws { try await call("POST", "events/\(id)/attend") }
    func resources(category: String? = nil, search: String? = nil) async throws -> [ResourceItem] {
        try await send("GET", "resources", query: [("category", category), ("search", search), ("limit", "50")])
    }
    func createResource(_ r: ResourceCreateRequest) async throws -> ResourceItem { try await send("POST", "resources", body: r) }
    func providers(focus: String? = nil, search: String? = nil) async throws -> [Provider] {
        try await send("GET", "providers", query: [("disability_focus", focus), ("search", search), ("limit", "50")])
    }
    func contact(_ r: ContactRequest) async throws { try await call("POST", "contact", body: r) }

    // MARK: safety: block, mute, delete account
    func block(_ id: String) async throws { try await call("POST", "user-actions/block/\(id)") }
    func unblock(_ id: String) async throws { try await call("DELETE", "user-actions/block/\(id)") }
    func mute(_ id: String) async throws { try await call("POST", "user-actions/mute/\(id)") }
    func unmute(_ id: String) async throws { try await call("DELETE", "user-actions/mute/\(id)") }
    func blocks() async throws -> [UserAction] { try await send("GET", "user-actions/blocks") }
    func mutes() async throws -> [UserAction] { try await send("GET", "user-actions/mutes") }
    func deleteAccount() async throws { try await call("DELETE", "privacy/delete-account") }

    // MARK: administrator (website /admin). The server answers 404 to everyone else.
    func adminAccess() async throws { try await call("GET", "seo-admin/access") }
    func adminOverview(days: Int) async throws -> JSONValue { try await send("GET", "seo-admin/overview", query: [("days", "\(days)")]) }
    func adminModeration(status: String) async throws -> JSONValue { try await send("GET", "seo-admin/moderation", query: [("status", status)]) }
    func adminModerate(kind: String, id: String, decision: String, reason: String) async throws -> JSONValue {
        try await send("POST", "seo-admin/moderation/\(kind)/\(id)", body: AdminDecision(decision: decision, reason: reason))
    }
    func adminSeoPages() async throws -> JSONValue { try await send("GET", "seo-admin/pages") }
    func adminSaveSeoPage(_ body: JSONValue) async throws { try await call("PUT", "seo-admin/pages", body: body) }
    func adminDeleteSeoPage(path: String) async throws { try await call("DELETE", "seo-admin/pages", query: [("path", path)]) }
    func adminStartLinkCheck() async throws { try await call("POST", "seo-admin/link-check") }
    func adminLinkCheck() async throws -> JSONValue { try await send("GET", "seo-admin/link-check/latest") }
}
