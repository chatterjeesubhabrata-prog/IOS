import Foundation

/// Screens that can be pushed onto a tab's navigation stack.
enum Route: Hashable {
    case post(String)
    case profile(String)
    case editProfile
    case chat(userId: String, name: String)
    case group(String)
    case newGroup
    case hashtag(String)
    case forum(String)
    case forums
    case events
    case resources
    case directory
    case search
    case bookmarks
    case groups
    case settings
    case blocked
    case guidelines
    case contact
    case admin
    case network
}

enum AppTab: String, Hashable, CaseIterable {
    case home, network, messages, alerts, menu
}

/// Where a notification or link should take the member.
struct DeepLink: Equatable {
    var tab: AppTab
    var route: Route?
}

enum DeepLinks {
    private static let idRe = try! NSRegularExpression(pattern: #"^[A-Za-z0-9_-]{1,64}$"#)
    static func isSafeId(_ s: String) -> Bool {
        idRe.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    private static func param(_ link: String, _ name: String) -> String? {
        guard let comps = URLComponents(string: link.hasPrefix("/") ? "https://x" + link : link) else { return nil }
        return comps.queryItems?.first { $0.name == name }?.value
    }

    /// Same mapping as the Android app (Notifier.routeFor). Anything unexpected opens Alerts.
    static func forNotification(_ n: AppNotification) -> DeepLink {
        let link = n.link ?? ""
        if n.type == "message", let actor = n.actorId, isSafeId(actor) {
            return DeepLink(tab: .messages, route: .chat(userId: actor, name: n.actorName ?? "Chat"))
        }
        return forLink(link) ?? DeepLink(tab: .alerts, route: nil)
    }

    /// Maps a website path such as "/feeds?post=ID" or "/profile/ID" to an in-app screen.
    /// Only well-formed ids are accepted, so a crafted link can't inject anything.
    static func forLink(_ link: String) -> DeepLink? {
        if let p = param(link, "post"), isSafeId(p) { return DeepLink(tab: .home, route: .post(p)) }
        if link.hasPrefix("/profile/") {
            let id = String(link.dropFirst("/profile/".count).prefix { $0 != "?" && $0 != "#" })
            return isSafeId(id) ? DeepLink(tab: .home, route: .profile(id)) : nil
        }
        if link.hasPrefix("/forums/") {
            let id = String(link.dropFirst("/forums/".count).prefix { $0 != "?" && $0 != "#" })
            return isSafeId(id) ? DeepLink(tab: .menu, route: .forum(id)) : nil
        }
        if link.hasPrefix("/messages") {
            if let g = param(link, "group"), isSafeId(g) { return DeepLink(tab: .messages, route: .group(g)) }
            return DeepLink(tab: .messages, route: nil)
        }
        if link.hasPrefix("/network") { return DeepLink(tab: .network, route: nil) }
        return nil
    }

    /// In-app links in post text (myenab://hashtag/x, myenab://profile/id).
    static func forAppURL(_ url: URL) -> Route? {
        guard url.scheme == "myenab" else { return nil }
        let value = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        switch url.host {
        case "hashtag": return value.isEmpty ? nil : .hashtag(value.removingPercentEncoding ?? value)
        case "profile": return isSafeId(value) ? .profile(value) : nil
        default: return nil
        }
    }
}

/// Entries of the ☰ Menu tab. The Admin dashboard is listed only for the administrator account
/// (the server decides who that is and refuses everyone else as well).
enum MenuItem: String, CaseIterable, Identifiable {
    case profile, forums, directory, events, resources, findPeople, groups, bookmarks
    case settings, admin, guidelines, userGuide, contact, accessibility

    var id: String { rawValue }

    static func items(for user: User) -> [MenuItem] {
        allCases.filter { $0 != .admin || user.isAdmin }
    }

    var title: String {
        switch self {
        case .profile: return "My profile"
        case .forums: return "Forums"
        case .directory: return "Directory"
        case .events: return "Events"
        case .resources: return "Resources"
        case .findPeople: return "Find people"
        case .groups: return "Group chats"
        case .bookmarks: return "Saved posts"
        case .settings: return "Settings"
        case .admin: return "Admin dashboard"
        case .guidelines: return "Community guidelines"
        case .userGuide: return "User guide"
        case .contact: return "Contact us"
        case .accessibility: return "Accessibility"
        }
    }

    var subtitle: String {
        switch self {
        case .profile: return "View and edit your profile"
        case .forums: return "Discussions by topic"
        case .directory: return "Accessible service providers"
        case .events: return "Workshops, meetups and webinars"
        case .resources: return "Guides, rights, health and more"
        case .findPeople: return "Search members"
        case .groups: return "Chat with several connections"
        case .bookmarks: return "Posts you saved"
        case .settings: return "Account, notifications, privacy"
        case .admin: return "Members, visits, publishing approval, SEO, link health"
        case .guidelines: return "How we keep MyEnAb safe"
        case .userGuide: return "How to use MyEnAb"
        case .contact: return "Questions, feedback, report a barrier"
        case .accessibility: return "Our commitment to inclusion"
        }
    }

    var systemImage: String {
        switch self {
        case .profile: return "person.crop.circle"
        case .forums: return "bubble.left.and.text.bubble.right"
        case .directory: return "building.2"
        case .events: return "calendar"
        case .resources: return "books.vertical"
        case .findPeople: return "magnifyingglass"
        case .groups: return "person.3"
        case .bookmarks: return "bookmark"
        case .settings: return "gearshape"
        case .admin: return "lock.shield"
        case .guidelines: return "hand.raised"
        case .userGuide: return "questionmark.circle"
        case .contact: return "envelope"
        case .accessibility: return "accessibility"
        }
    }
}
