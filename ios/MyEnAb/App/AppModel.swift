import Foundation
import Combine
import Observation
import UIKit

enum AuthState: Equatable {
    case loading
    case loggedOut(message: String?)
    case offline(String)
    case loggedIn(User)
}

/// App-wide state: the session, the unread counts and the icon number, navigation targets.
@MainActor
@Observable
final class AppModel {
    var auth: AuthState = .loading
    var unread = UnreadCounts()
    var pendingRequests = 0
    var badgeTotal: Int { BadgeMath.total(unread, pendingRequests: pendingRequests) }
    var lastSync: Date?
    var lastSyncError: String?
    var selectedTab: AppTab = .home
    var paths: [AppTab: [Route]] = [:]
    var toast: String?

    @ObservationIgnored let api: APIClient
    @ObservationIgnored let tokens: TokenStore
    @ObservationIgnored let realtime = Realtime()
    @ObservationIgnored let badge = BadgeService()
    @ObservationIgnored let isDemo: Bool
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var cancellables = Set<AnyCancellable>()
    @ObservationIgnored private var unreadTask: Task<Void, Never>?

    var me: User? { if case .loggedIn(let u) = auth { return u }; return nil }

    init(api: APIClient, tokens: TokenStore, defaults: UserDefaults = .standard, isDemo: Bool = false) {
        self.api = api
        self.tokens = tokens
        self.defaults = defaults
        self.isDemo = isDemo
        api.onSessionExpired = { [weak self] in self?.sessionExpired() }
        let rt = realtime
        Task { await api.refresher.setOnRenewed { token in
            Task { @MainActor in
                if let uid = JWT.userId(token) { rt.connect(userId: uid, token: token) }
            }
        } }
        realtime.onAuthRejected = { [weak self] in
            guard let self else { return }
            Task {
                let failed = self.tokens.accessToken
                if case .rejected = await self.api.refresher.refresh(failed: failed) { await self.sessionExpired() }
            }
        }
        realtime.onConnected = { [weak self] in self?.scheduleUnreadRefresh(after: 0.3) }
        realtime.events.sink { [weak self] event in
            switch event {
            case .newMessage, .notification, .newGroupMessage, .groupUpdated:
                MainActor.assumeIsolated { self?.scheduleUnreadRefresh() } // events are sent on the main actor
            default: break
            }
        }.store(in: &cancellables)
    }

    /// The app's real configuration (Keychain, live server), or the offline demo for UI tests.
    static func make() -> AppModel {
        #if DEBUG
        if let demo = DemoBackend.modelIfRequested() { return demo }
        #endif
        let tokens = KeychainTokenStore()
        // The Keychain survives uninstalling the app: don't silently restore an old session.
        if !UserDefaults.standard.bool(forKey: "installed") {
            tokens.clear()
            UserDefaults.standard.set(true, forKey: "installed")
        }
        return AppModel(api: APIClient(tokens: tokens), tokens: tokens)
    }

    static var isRunningUnitTests: Bool { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil }

    // MARK: session

    func restore() async {
        guard tokens.refreshToken != nil || tokens.accessToken != nil else { auth = .loggedOut(message: nil); return }
        do {
            onLoggedIn(try await api.me())
        } catch APIError.sessionExpired {
            await logout(message: "Your session ended. Please sign in again.")
        } catch let e as APIError where e.status == 401 {
            await logout(message: "Your session ended. Please sign in again.")
        } catch {
            auth = .offline(errorText(error))
        }
    }

    /// Password login. The refresh token keeps the member signed in; the password is never stored.
    func login(email: String, password: String) async throws {
        let res = try await api.login(email: email.trimmingCharacters(in: .whitespaces), password: password)
        tokens.accessToken = res.token
        tokens.refreshToken = res.refreshToken
        // /auth/me also says whether this is the administrator account (login's user object doesn't).
        let user = (try? await api.me()) ?? res.user
        onLoggedIn(user)
        // Ask once, right after signing in, so the icon number and alerts can work.
        if !isDemo { _ = await badge.requestPermission() }
    }

    private func onLoggedIn(_ user: User) {
        auth = .loggedIn(user)
        defaults.set(user.id, forKey: "me_id")
        if !isDemo, let t = tokens.accessToken { realtime.connect(userId: user.id, token: t) }
        Task { await refreshUnread() }
    }

    func updateMe(_ user: User) { if case .loggedIn = auth { auth = .loggedIn(user) } }

    func logout(message: String? = nil) async {
        if let rt = tokens.refreshToken, !isDemo { Task.detached { [api] in await api.logoutOnServer(refreshToken: rt) } }
        tokens.clear()
        realtime.disconnect()
        unread = UnreadCounts()
        pendingRequests = 0
        paths = [:]
        selectedTab = .home
        defaults.removeObject(forKey: "me_id")
        NewItemTracker(defaults: defaults).reset()
        await badge.clearAll()
        auth = .loggedOut(message: message)
    }

    private func sessionExpired() {
        guard case .loggedIn = auth else { return }
        Task { await logout(message: "Your session ended. Please sign in again.") }
    }

    // MARK: unread counts and the icon number

    func scheduleUnreadRefresh(after seconds: Double = 1.5) {
        unreadTask?.cancel()
        unreadTask = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            await refreshUnread()
        }
    }

    func refreshUnread() async {
        guard let me else { return }
        do {
            let counts = try await api.unreadCounts()
            let pending = (try? await api.pendingConnections())?.filter { $0.receiverId == me.id && $0.status == "pending" }.count ?? 0
            unread = counts
            pendingRequests = pending
            lastSync = Date()
            lastSyncError = nil
            await badge.apply(badgeTotal)
            // Anything already unread when the app is open has been seen.
            if let list = try? await api.unreadNotifications() { _ = NewItemTracker(defaults: defaults).newItems(list) }
        } catch {
            lastSyncError = errorText(error)
        }
    }

    /// Runs from BGAppRefreshTask: update the icon number and announce new items.
    func backgroundRefresh() async {
        BackgroundRefresh.schedule()
        guard tokens.refreshToken != nil, let meId = defaults.string(forKey: "me_id") else { return }
        guard let counts = try? await api.unreadCounts() else { return }
        let pending = (try? await api.pendingConnections())?.filter { $0.receiverId == meId && $0.status == "pending" }.count ?? 0
        unread = counts
        pendingRequests = pending
        lastSync = Date()
        await badge.apply(BadgeMath.total(counts, pendingRequests: pending))
        if let list = try? await api.unreadNotifications() {
            await badge.announce(NewItemTracker(defaults: defaults).newItems(list))
        }
    }

    func appBecameActive() {
        guard case .loggedIn = auth else { return }
        realtime.ensureConnected()
        scheduleUnreadRefresh(after: 0.3)
    }

    // MARK: navigation

    func open(_ link: DeepLink) {
        selectedTab = link.tab
        if let r = link.route { paths[link.tab, default: []].append(r) }
    }

    func push(_ route: Route) { paths[selectedTab, default: []].append(route) }

    func openNotification(_ n: AppNotification) {
        open(DeepLinks.forNotification(n))
        Task {
            try? await api.markRead(n.id)
            await refreshUnread()
        }
    }

    func show(_ message: String) {
        toast = message
        UIAccessibility.post(notification: .announcement, argument: message)
        Task {
            try? await Task.sleep(for: .seconds(3.5))
            if toast == message { toast = nil }
        }
    }
}
