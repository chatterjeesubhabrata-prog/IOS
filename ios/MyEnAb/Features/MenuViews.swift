import SwiftUI
import UserNotifications

/// The ☰ Menu tab (same entries as the Android app's menu).
struct MenuView: View {
    @Environment(AppModel.self) private var model
    let me: User
    @State private var confirmLogout = false

    var body: some View {
        List {
            Section {
                Button { model.push(.profile(me.id)) } label: { PersonRow(user: me) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens your profile")
            }
            Section {
                ForEach(MenuItem.items(for: me).filter { $0 != .profile }) { item in
                    Button { open(item) } label: {
                        HStack(spacing: 14) {
                            Image(systemName: item.systemImage).frame(width: 28).foregroundStyle(Color.accentColor).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title).foregroundStyle(.primary)
                                Text(item.subtitle).font(.footnote).foregroundStyle(Color.subtle)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("menu.\(item.rawValue)")
                }
            }
            Section {
                Button("Log out", role: .destructive) { confirmLogout = true }
            } footer: {
                FootnoteText("MyEnAb \(AppConfig.version) · REENGINEERED ABILITY FOUNDATIONS")
            }
        }
        .navigationTitle("Menu")
        .confirmationDialog("Log out of MyEnAb?", isPresented: $confirmLogout, titleVisibility: .visible) {
            Button("Log out", role: .destructive) { Task { await model.logout() } }
        }
    }

    private func open(_ item: MenuItem) {
        switch item {
        case .profile: model.push(.profile(me.id))
        case .forums: model.push(.forums)
        case .directory: model.push(.directory)
        case .events: model.push(.events)
        case .resources: model.push(.resources)
        case .findPeople: model.push(.search)
        case .groups: model.push(.groups)
        case .bookmarks: model.push(.bookmarks)
        case .settings: model.push(.settings)
        case .admin: model.push(.admin)
        case .guidelines: model.push(.guidelines)
        case .contact: model.push(.contact)
        case .userGuide: UIApplication.shared.open(AppConfig.web("/user-guide"))
        case .accessibility: UIApplication.shared.open(AppConfig.web("/accessibility"))
        }
    }
}

struct ContactView: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var email = ""
    @State private var subject = ""
    @State private var message = ""
    @State private var sending = false
    @State private var error: String?
    @State private var sent = false

    var body: some View {
        Form {
            if sent {
                Section { Label("Thanks! We'll reply by email.", systemImage: "checkmark.circle") }
            }
            Section("Your details") {
                TextField("Name", text: $name, prompt: Prompt.text("Name")).textContentType(.name)
                TextField("Email", text: $email, prompt: Prompt.text("Email")).textContentType(.emailAddress).keyboardType(.emailAddress).textInputAutocapitalization(.never)
            }
            Section("Message") {
                TextField("Subject", text: $subject, prompt: Prompt.text("Subject"))
                TextField("How can we help?", text: $message, prompt: Prompt.text("How can we help?"), axis: .vertical).lineLimit(5...12)
            }
            if let error { Text(error).foregroundStyle(.red) }
            Button(sending ? "Sending…" : "Send message") { Task { await send() } }
                .disabled(sending || name.isEmpty || !email.contains("@") || subject.isEmpty || message.count < 10)
            Section {
                Link("Email \(AppConfig.supportEmail)", destination: URL(string: "mailto:\(AppConfig.supportEmail)")!)
            } footer: { FootnoteText("Messages need at least 10 characters.") }
        }
        .navigationTitle("Contact us")
        .onAppear {
            if name.isEmpty { name = model.me?.name ?? "" }
            if email.isEmpty { email = model.me?.email ?? "" }
        }
    }

    private func send() async {
        sending = true; error = nil
        do {
            try await model.api.contact(ContactRequest(name: name, email: email, subject: subject, message: message))
            sent = true; subject = ""; message = ""
            model.show("Message sent")
        } catch { self.error = errorText(error) }
        sending = false
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var deleting = false

    var body: some View {
        List {
            Section("Account") {
                if let email = model.me?.email { LabeledContent("Email", value: email) }
                Button { model.push(.editProfile) } label: { Label("Edit profile", systemImage: "person.text.rectangle") }
                Button { model.push(.blocked) } label: { Label("Blocked and muted members", systemImage: "hand.raised") }
                WebLinkRow(title: "Change password (website)", path: "/settings", systemImage: "key")
            }
            BadgeDiagnosticsSection()
            Section("Privacy and safety") {
                Button { model.push(.guidelines) } label: { Label("Community guidelines", systemImage: "hand.raised.square") }
                WebLinkRow(title: "Privacy Policy", path: "/privacy", systemImage: "lock.doc")
                WebLinkRow(title: "Terms of Service", path: "/terms", systemImage: "doc.text")
                WebLinkRow(title: "Download a copy of my data (website)", path: "/settings", systemImage: "square.and.arrow.down")
                Button(role: .destructive) { deleting = true } label: { Label("Delete my account", systemImage: "trash") }
            }
            Section("About") {
                LabeledContent("Version", value: AppConfig.version)
                WebLinkRow(title: "www.myenab.com", path: "/")
            }
        }
        .navigationTitle("Settings")
        .sheet(isPresented: $deleting) { DeleteAccountView() }
    }
}

/// Shows why the number on the app icon might not appear, and fixes what can be fixed.
struct BadgeDiagnosticsSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @State private var diag: BadgeService.Diagnostics?

    var body: some View {
        Section {
            if let d = diag {
                check("Notifications allowed", d.notifications == .authorized || d.notifications == .provisional)
                check("Badge on the app icon allowed", d.badges)
                check("Background App Refresh on", d.backgroundRefresh)
                if let err = model.lastSyncError {
                    check("Last check failed: \(err)", false)
                } else if let at = model.lastSync {
                    check("Unread count checked \(at.formatted(.relative(presentation: .named)))", true)
                }
                Text("Unread right now: \(model.badgeTotal) (messages \(model.unread.messages), requests \(max(model.unread.network, model.pendingRequests)), other \(model.unread.general))")
                    .font(.footnote)
                if d.notifications == .notDetermined {
                    Button("Allow notifications") { Task { _ = await model.badge.requestPermission(); await reload() } }
                } else if d.notifications == .denied || !d.badges || !d.backgroundRefresh {
                    Button("Open iPhone Settings for MyEnAb") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
                Button("Check now") { Task { await model.refreshUnread(); await reload() } }
            } else {
                ProgressView()
            }
        } header: {
            SectionTitle("App icon number")
        } footer: {
            FootnoteText("The MyEnAb icon shows your unread messages, friend requests and notifications. It updates when you open the app and from time to time in the background (iPhone decides how often).")
        }
        .task { await reload() }
        .onChange(of: phase) { _, p in if p == .active { Task { await reload() } } }
    }

    private func check(_ label: String, _ ok: Bool) -> some View {
        Label {
            Text(label)
        } icon: {
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.octagon.fill").foregroundStyle(ok ? .green : .red)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(ok ? "yes" : "no, needs attention")")
    }

    private func reload() async { diag = await model.badge.diagnostics() }
}
