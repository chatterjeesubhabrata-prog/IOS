import SwiftUI

struct NotificationsView: View {
    @Environment(AppModel.self) private var model
    @State private var category: String = "all"
    @State private var items: [AppNotification]?
    @State private var error: String?

    private let categories: [Choice] = [Choice("all", "All"), Choice("general", "Activity"), Choice("network", "Network"), Choice("messages", "Messages")]

    var body: some View {
        VStack(spacing: 0) {
            Picker("Show", selection: $category) {
                ForEach(categories) { Text($0.label).tag($0.key) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal).padding(.vertical, 8)
            Loadable(value: items, error: error, retry: load) { list in
                List {
                    if list.isEmpty {
                        ContentUnavailableView("You're all caught up", systemImage: "bell", description: Text("New likes, comments, requests and messages appear here."))
                    }
                    ForEach(list) { n in
                        Button { model.openNotification(n); markLocallyRead(n) } label: { row(n) }
                            .buttonStyle(.plain)
                    }
                }
                .listStyle(.plain)
                .refreshable { await load() }
            }
        }
        .navigationTitle("Alerts")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Mark all read") { Task { await markAll() } }
                    .disabled(items?.contains { !$0.isRead } != true)
            }
        }
        .task(id: category) { items = nil; await load() }
        .onReceive(model.realtime.events) { e in
            if case .notification = e { Task { await load() } }
        }
    }

    private func row(_ n: AppNotification) -> some View {
        HStack(alignment: .top, spacing: 12) {
            AvatarView(name: n.actorName ?? "MyEnAb", url: n.actorAvatar, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(RichText.plain(n.message)).font(n.isRead ? .body : .body.weight(.semibold))
                Text(TimeText.ago(n.createdAt)).font(.caption).foregroundStyle(Color.subtle)
            }
            Spacer()
            if !n.isRead { Circle().fill(Color.accentColor).frame(width: 10, height: 10).padding(.top, 6) }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(n.isRead ? "" : "Unread. ")\(RichText.plain(n.message)), \(TimeText.agoLong(n.createdAt))")
        .accessibilityAddTraits(.isButton)
    }

    private func markLocallyRead(_ n: AppNotification) {
        items = items?.map { var c = $0; if c.id == n.id { c.isRead = true }; return c }
    }

    private func load() async {
        do {
            items = try await model.api.notifications(category: category == "all" ? nil : category)
            error = nil
        } catch { if items == nil { self.error = errorText(error) } }
    }

    private func markAll() async {
        do {
            try await model.api.readAll(category: category == "all" ? nil : category)
            items = items?.map { var c = $0; c.isRead = true; return c }
            await model.refreshUnread()
            model.show("All marked as read")
        } catch { model.show(errorText(error)) }
    }
}
