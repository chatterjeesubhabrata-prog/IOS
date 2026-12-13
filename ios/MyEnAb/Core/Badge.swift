import Foundation
import UIKit
import UserNotifications
import BackgroundTasks

/// The number on the app icon: unread messages + friend requests + other notifications,
/// the same total as the website's header icons (and the Android app).
enum BadgeMath {
    static func total(_ c: UnreadCounts, pendingRequests: Int) -> Int {
        max(0, c.messages) + max(0, max(c.network, pendingRequests)) + max(0, c.general)
    }
}

/// Remembers which unread notifications the member was already told about, so background
/// refresh only announces new ones. The first run only records what is there (no flood).
struct NewItemTracker {
    let defaults: UserDefaults
    var key = "seen_notification_ids"

    func newItems(_ unread: [AppNotification]) -> [AppNotification] {
        let ids = unread.map(\.id)
        guard let seen = defaults.stringArray(forKey: key) else {
            defaults.set(Array(ids.suffix(300)), forKey: key)
            return []
        }
        let seenSet = Set(seen)
        let fresh = unread.filter { !seenSet.contains($0.id) }
        defaults.set(Array((seen + fresh.map(\.id)).suffix(300)), forKey: key)
        return fresh
    }

    func reset() { defaults.removeObject(forKey: key) }
}

@MainActor
final class BadgeService {
    private let center = UNUserNotificationCenter.current()

    func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .badge, .sound])) ?? false
    }

    func apply(_ total: Int) async {
        try? await center.setBadgeCount(max(0, total))
    }

    /// Local notifications for new unread items found by a background refresh.
    func announce(_ items: [AppNotification]) async {
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        for n in items.prefix(5) {
            let content = UNMutableNotificationContent()
            content.title = n.type == "message" ? (n.actorName ?? "New message") : "MyEnAb"
            content.body = RichText.plain(n.message)
            content.sound = .default
            content.threadIdentifier = n.category ?? "general"
            var info: [String: String] = ["id": n.id, "type": n.type]
            if let l = n.link { info["link"] = l }
            if let a = n.actorId { info["actor_id"] = a }
            if let a = n.actorName { info["actor_name"] = a }
            content.userInfo = info
            try? await center.add(UNNotificationRequest(identifier: "n-\(n.id)", content: content, trigger: nil))
        }
    }

    func clearAll() async {
        center.removeAllDeliveredNotifications()
        center.removeAllPendingNotificationRequests()
        try? await center.setBadgeCount(0)
    }

    struct Diagnostics {
        var notifications: UNAuthorizationStatus
        var badges: Bool
        var backgroundRefresh: Bool
    }

    func diagnostics() async -> Diagnostics {
        let s = await center.notificationSettings()
        return Diagnostics(
            notifications: s.authorizationStatus,
            badges: s.badgeSetting == .enabled,
            backgroundRefresh: UIApplication.shared.backgroundRefreshStatus == .available
        )
    }

    /// Rebuilds a notification from a tapped local notification's userInfo.
    nonisolated static func notification(from info: [AnyHashable: Any]) -> AppNotification? {
        guard let id = info["id"] as? String else { return nil }
        return AppNotification(id: id, type: info["type"] as? String ?? "", link: info["link"] as? String,
                               actorId: info["actor_id"] as? String, actorName: info["actor_name"] as? String)
    }
}

/// Best-effort background refresh (iOS decides when it runs, typically a few times a day,
/// more often for apps that are opened often). A live count needs Apple push (backend change).
enum BackgroundRefresh {
    static let id = "com.myenab.app.refresh"

    static func schedule() {
        let req = BGAppRefreshTaskRequest(identifier: id)
        req.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(req)
    }
}
