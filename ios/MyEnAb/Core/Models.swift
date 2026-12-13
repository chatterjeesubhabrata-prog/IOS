import Foundation

// Shapes mirror backend/app/models/*.py and the endpoint return values (same as the Android app).
// Every model decodes leniently: missing or null fields fall back to defaults.

struct User: Identifiable, Hashable {
    var id: String = ""
    var email: String? = nil
    var name: String = ""
    var userType: String? = nil
    var organizationName: String? = nil
    var disabilityCategories: [String] = []
    var bio: String? = nil
    var location: String? = nil
    var avatarUrl: String? = nil
    var isVerified: Bool = false
    var isPrivate: Bool = false
    var onboardingComplete: Bool = true
    var authProvider: String? = nil
    var createdAt: String? = nil
    /// Set by GET/PUT /auth/me for the administrator account (decided by the server).
    var isAdmin: Bool = false

    var displayName: String { name.isEmpty ? "Member" : name }
}

extension User: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = c.v("id", "")
        email = c.opt("email")
        name = c.v("name", "")
        userType = c.opt("user_type")
        organizationName = c.opt("organization_name")
        disabilityCategories = c.v("disability_categories", [])
        bio = c.opt("bio")
        location = c.opt("location")
        avatarUrl = c.opt("avatar_url")
        isVerified = c.v("is_verified", false)
        isPrivate = c.v("is_private", false)
        onboardingComplete = c.v("onboarding_complete", true)
        authProvider = c.opt("auth_provider")
        createdAt = c.opt("created_at")
        isAdmin = c.v("is_admin", false)
    }
}

struct LoginResponse: Decodable {
    var token: String
    var user: User
    var refreshToken: String?
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        token = try c.req("token")
        user = c.v("user", User())
        refreshToken = c.opt("refresh_token")
    }
}

struct TokenResponse: Decodable {
    var token: String
    var refreshToken: String?
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        token = try c.req("token")
        refreshToken = c.opt("refresh_token")
    }
}

struct MessageResult: Decodable {
    var message: String?
    var requiresVerification: Bool
    var emailSent: Bool
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        message = c.opt("message")
        requiresVerification = c.v("requires_verification", false)
        emailSent = c.v("email_sent", false)
    }
}

struct Post: Identifiable, Hashable {
    var id: String
    var content: String = ""
    var visibility: String = "public"
    var authorId: String = ""
    var authorName: String = ""
    var authorAvatar: String? = nil
    var createdAt: String? = nil
    var reactions: [String: Int] = [:]
    var userReaction: String? = nil
    var commentsCount: Int = 0
    var isRepost: Bool = false
    var originalPost: JSONValue? = nil
    var isBookmarked: Bool = false
    var hashtags: [String] = []

    var totalReactions: Int { reactions.values.reduce(0, +) }

    /// Local (optimistic) result of tapping a reaction; mirrors interaction_service.toggle_reaction.
    func withReaction(_ type: String) -> Post {
        var p = self
        var counts = reactions
        func bump(_ k: String?, _ d: Int) { if let k { counts[k] = max(0, (counts[k] ?? 0) + d) } }
        if userReaction == type {
            bump(type, -1); p.userReaction = nil
        } else if userReaction == nil {
            bump(type, 1); p.userReaction = type
        } else {
            bump(userReaction, -1); bump(type, 1); p.userReaction = type
        }
        p.reactions = counts.filter { $0.value > 0 }
        return p
    }
}

extension Post: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = try c.req("id")
        content = c.v("content", "")
        visibility = c.v("visibility", "public")
        authorId = c.v("author_id", "")
        authorName = c.v("author_name", "")
        authorAvatar = c.opt("author_avatar")
        createdAt = c.opt("created_at")
        reactions = c.v("reactions", [:])
        userReaction = c.opt("user_reaction")
        commentsCount = c.v("comments_count", 0)
        isRepost = c.v("is_repost", false)
        originalPost = c.opt("original_post")
        isBookmarked = c.v("is_bookmarked", false)
        hashtags = c.v("hashtags", [])
    }
}

struct Comment: Identifiable, Hashable {
    var id: String
    var postId: String = ""
    var parentId: String? = nil
    var content: String = ""
    var authorId: String = ""
    var authorName: String = ""
    var authorAvatar: String? = nil
    var createdAt: String? = nil
    var reactions: [String: Int] = [:]
    var userReaction: String? = nil
    var replies: [Comment] = []
    var isPinned: Bool = false
}

extension Comment: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = try c.req("id")
        postId = c.v("post_id", "")
        parentId = c.opt("parent_id")
        content = c.v("content", "")
        authorId = c.v("author_id", "")
        authorName = c.v("author_name", "")
        authorAvatar = c.opt("author_avatar")
        createdAt = c.opt("created_at")
        reactions = c.v("reactions", [:])
        userReaction = c.opt("user_reaction")
        replies = c.v("replies", [])
        isPinned = c.v("is_pinned", false)
    }
}

struct Connection: Identifiable, Hashable {
    var id: String
    var senderId: String = ""
    var senderName: String? = nil
    var receiverId: String = ""
    var receiverName: String? = nil
    var status: String = "pending"
    var createdAt: String? = nil

    func otherId(_ me: String) -> String { senderId == me ? receiverId : senderId }
    func otherName(_ me: String) -> String { (senderId == me ? receiverName : senderName) ?? "Member" }
}

extension Connection: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = try c.req("id")
        senderId = c.v("sender_id", "")
        senderName = c.opt("sender_name")
        receiverId = c.v("receiver_id", "")
        receiverName = c.opt("receiver_name")
        status = c.v("status", "pending")
        createdAt = c.opt("created_at")
    }
}

struct Relationship: Decodable, Hashable {
    var isConnected = false
    var isFollowing = false
    var isFollower = false
    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        isConnected = c.v("is_connected", false)
        isFollowing = c.v("is_following", false)
        isFollower = c.v("is_follower", false)
    }
}

struct AppNotification: Identifiable, Hashable {
    var id: String
    var type: String = ""
    /// "messages", "network" or "general".
    var category: String? = nil
    var message: String = ""
    var link: String? = nil
    var entityId: String? = nil
    var actorId: String? = nil
    var actorName: String? = nil
    var actorAvatar: String? = nil
    var isRead: Bool = false
    var createdAt: String? = nil
}

extension AppNotification: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = try c.req("id")
        type = c.v("type", "")
        category = c.opt("category")
        message = c.v("message", "")
        link = c.opt("link")
        entityId = c.opt("entity_id")
        actorId = c.opt("actor_id")
        actorName = c.opt("actor_name")
        actorAvatar = c.opt("actor_avatar")
        isRead = c.v("is_read", false)
        createdAt = c.opt("created_at")
    }
}

struct UnreadCounts: Decodable, Hashable {
    var messages = 0
    var network = 0
    var general = 0
    init(messages: Int = 0, network: Int = 0, general: Int = 0) {
        self.messages = messages; self.network = network; self.general = general
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        messages = c.v("messages", 0)
        network = c.v("network", 0)
        general = c.v("general", 0)
    }
}

struct Conversation: Identifiable, Hashable {
    var userId: String
    var userName: String = ""
    var lastMessage: String = ""
    var lastMessageTime: String? = nil
    var unreadCount: Int = 0
    var lastSenderId: String? = nil
    var lastStatus: String? = nil
    var id: String { userId }
}

extension Conversation: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        userId = try c.req("user_id")
        userName = c.v("user_name", "")
        lastMessage = c.v("last_message", "")
        lastMessageTime = c.opt("last_message_time")
        unreadCount = c.v("unread_count", 0)
        lastSenderId = c.opt("last_sender_id")
        lastStatus = c.opt("last_status")
    }
}

struct ReplyPreview: Hashable {
    var id: String
    var senderId: String = ""
    var senderName: String? = nil
    var content: String = ""
}

extension ReplyPreview: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = try c.req("id")
        senderId = c.v("sender_id", "")
        senderName = c.opt("sender_name")
        content = c.v("content", "")
    }
}

struct ChatMessage: Identifiable, Hashable {
    var id: String
    var senderId: String = ""
    var senderName: String = ""
    var recipientId: String = ""
    var content: String = ""
    var isRead: Bool = false
    var createdAt: String? = nil
    /// "sent" (one tick), "delivered" (two grey ticks), "read" (two blue ticks).
    var status: String = "sent"
    var replyTo: ReplyPreview? = nil
}

extension ChatMessage: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = try c.req("id")
        senderId = c.v("sender_id", "")
        senderName = c.v("sender_name", "")
        recipientId = c.v("recipient_id", "")
        content = c.v("content", "")
        isRead = c.v("is_read", false)
        createdAt = c.opt("created_at")
        status = c.v("status", "sent")
        replyTo = c.opt("reply_to")
    }
}

struct GroupMember: Identifiable, Hashable {
    var id: String
    var name: String = ""
    var isAdmin: Bool = false
}

extension GroupMember: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = try c.req("id")
        name = c.v("name", "")
        isAdmin = c.v("is_admin", false)
    }
}

struct ChatGroup: Identifiable, Hashable {
    var id: String
    var name: String = ""
    var createdBy: String = ""
    var adminIds: [String] = []
    var members: [GroupMember] = []
    var lastMessage: String? = nil
    var lastMessageTime: String? = nil
    var lastSenderName: String? = nil
    var unreadCount: Int = 0
}

extension ChatGroup: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = try c.req("id")
        name = c.v("name", "")
        createdBy = c.v("created_by", "")
        adminIds = c.v("admin_ids", [])
        members = c.v("members", [])
        lastMessage = c.opt("last_message")
        lastMessageTime = c.opt("last_message_time")
        lastSenderName = c.opt("last_sender_name")
        unreadCount = c.v("unread_count", 0)
    }
}

struct GroupMessage: Identifiable, Hashable {
    var id: String
    var groupId: String = ""
    var senderId: String = ""
    var senderName: String = ""
    var content: String = ""
    var recipientIds: [String] = []
    var deliveredTo: [String] = []
    var readBy: [String] = []
    var status: String = "sent"
    var replyTo: ReplyPreview? = nil
    var isSystem: Bool = false
    var createdAt: String? = nil
}

extension GroupMessage: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = try c.req("id")
        groupId = c.v("group_id", "")
        senderId = c.v("sender_id", "")
        senderName = c.v("sender_name", "")
        content = c.v("content", "")
        recipientIds = c.v("recipient_ids", [])
        deliveredTo = c.v("delivered_to", [])
        readBy = c.v("read_by", [])
        status = c.v("status", "sent")
        replyTo = c.opt("reply_to")
        isSystem = c.v("is_system", false)
        createdAt = c.opt("created_at")
    }
}

struct ForumPost: Identifiable, Hashable {
    var id: String
    var title: String = ""
    var content: String = ""
    var category: String = "general"
    var tags: [String] = []
    var authorId: String = ""
    var authorName: String = ""
    var authorType: String = ""
    var createdAt: String? = nil
    var likes: Int = 0
    var commentsCount: Int = 0
    var hashtags: [String] = []
}

extension ForumPost: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = try c.req("id")
        title = c.v("title", "")
        content = c.v("content", "")
        category = c.v("category", "general")
        tags = c.v("tags", [])
        authorId = c.v("author_id", "")
        authorName = c.v("author_name", "")
        authorType = c.v("author_type", "")
        createdAt = c.opt("created_at")
        likes = c.v("likes", 0)
        commentsCount = c.v("comments_count", 0)
        hashtags = c.v("hashtags", [])
    }
}

struct ForumComment: Identifiable, Hashable {
    var id: String
    var postId: String = ""
    var content: String = ""
    var authorId: String = ""
    var authorName: String = ""
    var createdAt: String? = nil
    var parentId: String? = nil
    var replyToName: String? = nil
}

extension ForumComment: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = try c.req("id")
        postId = c.v("post_id", "")
        content = c.v("content", "")
        authorId = c.v("author_id", "")
        authorName = c.v("author_name", "")
        createdAt = c.opt("created_at")
        parentId = c.opt("parent_id")
        replyToName = c.opt("reply_to_name")
    }
}

struct EventItem: Identifiable, Hashable {
    var id: String
    var title: String = ""
    var description: String = ""
    var eventType: String = ""
    var location: String = ""
    var isVirtual: Bool = false
    var virtualLink: String? = nil
    var startDate: String? = nil
    var endDate: String? = nil
    var accessibilityFeatures: [String] = []
    var organizerName: String = ""
    var attendeesCount: Int = 0
}

extension EventItem: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = try c.req("id")
        title = c.v("title", "")
        description = c.v("description", "")
        eventType = c.v("event_type", "")
        location = c.v("location", "")
        isVirtual = c.v("is_virtual", false)
        virtualLink = c.opt("virtual_link")
        startDate = c.opt("start_date")
        endDate = c.opt("end_date")
        accessibilityFeatures = c.v("accessibility_features", [])
        organizerName = c.v("organizer_name", "")
        attendeesCount = c.v("attendees_count", 0)
    }
}

struct ResourceItem: Identifiable, Hashable {
    var id: String
    var title: String = ""
    var description: String = ""
    var category: String = ""
    var url: String? = nil
    var content: String? = nil
    var tags: [String] = []
    var authorName: String = ""
    var createdAt: String? = nil
}

extension ResourceItem: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = try c.req("id")
        title = c.v("title", "")
        description = c.v("description", "")
        category = c.v("category", "")
        url = c.opt("url")
        content = c.opt("content")
        tags = c.v("tags", [])
        authorName = c.v("author_name", "")
        createdAt = c.opt("created_at")
    }
}

struct Provider: Identifiable, Hashable {
    var id: String
    var name: String = ""
    var description: String = ""
    var services: [String] = []
    var disabilityFocus: [String] = []
    var location: String = ""
    var website: String? = nil
    var email: String? = nil
    var phone: String? = nil
    var isVerified: Bool = false
    var rating: Double = 0
    var reviewsCount: Int = 0
}

extension Provider: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = try c.req("id")
        name = c.v("name", "")
        description = c.v("description", "")
        services = c.v("services", [])
        disabilityFocus = c.v("disability_focus", [])
        location = c.v("location", "")
        website = c.opt("website")
        email = c.opt("email")
        phone = c.opt("phone")
        isVerified = c.v("is_verified", false)
        rating = c.v("rating", 0.0)
        reviewsCount = c.v("reviews_count", 0)
    }
}

struct UserAction: Decodable, Hashable {
    var userId = ""
    var targetId = ""
    var actionType = ""
    init(userId: String = "", targetId: String = "", actionType: String = "") {
        self.userId = userId; self.targetId = targetId; self.actionType = actionType
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        userId = c.v("user_id", "")
        targetId = c.v("target_id", "")
        actionType = c.v("action_type", "")
    }
}

// MARK: - Request bodies (encoded with snake_case keys by APIClient)

struct LoginRequest: Encodable { var email: String; var password: String; var client = "ios" }
struct RegisterRequest: Encodable {
    var email: String
    var password: String
    var name: String
    var userType: String
    var organizationName: String?
    var disabilityCategories: [String]
    var location: String?
    var privacyConsent: Bool
    var tosConsent: Bool
}
struct EmailBody: Encodable { var email: String }
struct RefreshRequest: Encodable { var refreshToken: String }
struct UserUpdate: Encodable {
    var name: String?
    var bio: String?
    var location: String?
    var organizationName: String?
    var isPrivate: Bool?
    var userType: String?
    var disabilityCategories: [String]?
}
struct CreatePostRequest: Encodable { var content: String; var visibility: String; var hashtags: [String]; var mentions: [String] = [] }
struct RepostRequest: Encodable { var commentary: String? }
struct CommentRequest: Encodable { var content: String; var parentId: String? }
struct ReactionRequest: Encodable { var reactionType: String }
struct ConnectionAction: Encodable { var action: String }
struct SendMessageRequest: Encodable { var recipientId: String; var content: String; var replyToId: String? }
struct GroupCreateRequest: Encodable { var name: String; var memberIds: [String] }
struct GroupMessageRequest: Encodable { var content: String; var replyToId: String? }
struct GroupMembersRequest: Encodable { var memberIds: [String] }
struct GroupRenameRequest: Encodable { var name: String }
struct ForumPostRequest: Encodable { var title: String; var content: String; var category: String; var tags: [String]; var mentions: [String] = [] }
struct ForumCommentRequest: Encodable { var content: String; var parentId: String?; var mentions: [String] = [] }
struct EventCreateRequest: Encodable {
    var title: String
    var description: String
    var eventType: String
    var location: String
    var isVirtual: Bool
    var virtualLink: String?
    var startDate: String
    var accessibilityFeatures: [String]
}
struct ResourceCreateRequest: Encodable {
    var title: String
    var description: String
    var category: String
    var url: String?
    var content: String?
    var tags: [String]
}
struct ContactRequest: Encodable { var name: String; var email: String; var subject: String; var message: String }
struct AdminDecision: Encodable { var decision: String; var reason: String }
