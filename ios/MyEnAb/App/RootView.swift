import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack(alignment: .bottom) {
            switch model.auth {
            case .loading:
                ProgressView("Opening MyEnAb…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loggedOut(let message):
                AuthFlowView(notice: message)
            case .offline(let message):
                OfflineView(message: message)
            case .loggedIn(let me):
                MainTabs(me: me)
            }
            if let toast = model.toast {
                Text(toast)
                    .font(.callout)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .padding(.bottom, 90)
                    .padding(.horizontal)
                    .transition(.opacity)
                    .accessibilityAddTraits(.isStaticText)
            }
        }
        .animation(.default, value: model.toast)
        .task {
            guard !AppModel.isRunningUnitTests else { return }
            if case .loading = model.auth { await model.restore() }
        }
    }
}

struct OfflineView: View {
    @Environment(AppModel.self) private var model
    let message: String
    @State private var busy = false

    var body: some View {
        ContentUnavailableView {
            Label("You're offline", systemImage: "wifi.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            Button {
                busy = true
                Task { await model.restore(); busy = false }
            } label: { Text(busy ? "Trying…" : "Try again") }
                .buttonStyle(.borderedProminent)
                .disabled(busy)
            Button("Sign out", role: .destructive) { Task { await model.logout() } }
        }
    }
}

struct MainTabs: View {
    @Environment(AppModel.self) private var model
    let me: User

    init(me: User) {
        self.me = me
        // Badge numbers: white on a darker red (about 6:1 contrast; the system red is about 3.5:1).
        let item = UITabBarItem.appearance()
        item.badgeColor = UIColor(red: 0.70, green: 0.07, blue: 0.10, alpha: 1)
        // Tabs that aren't selected: readable grey instead of the faint system grey.
        UITabBar.appearance().unselectedItemTintColor = UIColor(Color.subtle)
    }

    private func path(_ tab: AppTab) -> Binding<[Route]> {
        Binding(get: { model.paths[tab] ?? [] }, set: { model.paths[tab] = $0 })
    }

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.selectedTab) {
            NavigationStack(path: path(.home)) { FeedView().routes() }
                .tabItem { Label("Home", systemImage: "house") }
                .tag(AppTab.home)
            NavigationStack(path: path(.network)) { NetworkView().routes() }
                .tabItem { Label("Network", systemImage: "person.2") }
                .badge(max(model.unread.network, model.pendingRequests))
                .tag(AppTab.network)
            NavigationStack(path: path(.messages)) { MessagesHomeView().routes() }
                .tabItem { Label("Messages", systemImage: "bubble.left.and.bubble.right") }
                .badge(model.unread.messages)
                .tag(AppTab.messages)
            NavigationStack(path: path(.alerts)) { NotificationsView().routes() }
                .tabItem { Label("Alerts", systemImage: "bell") }
                .badge(model.unread.general)
                .tag(AppTab.alerts)
            NavigationStack(path: path(.menu)) { MenuView(me: me).routes() }
                .tabItem { Label("Menu", systemImage: "line.3.horizontal") }
                .tag(AppTab.menu)
        }
        .environment(\.openURL, OpenURLAction { url in
            if let route = DeepLinks.forAppURL(url) { model.push(route); return .handled }
            return .systemAction
        })
    }
}

extension View {
    /// Registers every in-app screen for a tab's NavigationStack.
    func routes() -> some View {
        navigationDestination(for: Route.self) { RouteView(route: $0) }
    }
}

struct RouteView: View {
    @Environment(AppModel.self) private var model
    let route: Route

    var body: some View {
        switch route {
        case .post(let id): PostDetailView(postId: id)
        case .profile(let id): ProfileView(userId: id)
        case .editProfile: EditProfileView()
        case .chat(let userId, let name): ChatView(peerId: userId, peerName: name)
        case .group(let id): GroupChatView(groupId: id)
        case .newGroup: NewGroupView()
        case .hashtag(let tag): FeedView(hashtag: tag)
        case .forum(let id): ForumDetailView(forumId: id)
        case .forums: ForumsView()
        case .events: EventsView()
        case .resources: ResourcesView()
        case .directory: DirectoryView()
        case .search: SearchPeopleView()
        case .bookmarks: BookmarksView()
        case .groups: GroupsView()
        case .settings: SettingsView()
        case .blocked: BlockedUsersView()
        case .guidelines: GuidelinesView()
        case .contact: ContactView()
        case .network: NetworkView()
        case .admin:
            if model.me?.isAdmin == true { AdminView() } else { NotAllowedView() }
        }
    }
}

struct NotAllowedView: View {
    var body: some View {
        ContentUnavailableView("Not available", systemImage: "lock", description: Text("This area is only for the MyEnAb administrator."))
    }
}
