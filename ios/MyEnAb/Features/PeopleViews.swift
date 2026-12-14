import SwiftUI

struct ProfileView: View {
    @Environment(AppModel.self) private var model
    let userId: String
    @State private var user: User?
    @State private var error: String?
    @State private var relationship = Relationship()
    @State private var connection: Connection?
    @State private var blocked = false
    @State private var muted = false
    @State private var busy = false
    @State private var report: ReportTarget?
    @State private var confirmBlock = false
    @State private var confirmRemove = false

    private var isMe: Bool { userId == model.me?.id }

    var body: some View {
        Loadable(value: user, error: error, retry: load) { u in
            List {
                Section { header(u) }
                if !isMe { Section { actions(u) } }
                if let bio = u.bio, !bio.isEmpty, canSeeDetails(u) {
                    Section("About") { Text(bio) }
                }
                if !u.disabilityCategories.isEmpty, canSeeDetails(u) {
                    Section("Communities") {
                        ForEach(u.disabilityCategories, id: \.self) { Text(Labels.label(Labels.disabilityCategories, $0)) }
                    }
                }
                if u.isPrivate && !canSeeDetails(u) {
                    Section { Label("This profile is private. Connect to see more.", systemImage: "lock") }
                }
            }
            .refreshable { await load() }
        }
        .navigationTitle(user?.displayName ?? "Profile")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isMe {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Edit") { model.push(.editProfile) }
                }
            } else if let u = user {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(role: .destructive) {
                            report = ReportTarget(kind: "member", id: u.id, ownerId: u.id, ownerName: u.displayName, excerpt: u.bio)
                        } label: { Label("Report member", systemImage: "flag") }
                        Button { Task { await toggleMute() } } label: {
                            Label(muted ? "Unmute" : "Mute", systemImage: muted ? "speaker.wave.2" : "speaker.slash")
                        }
                        Button(role: blocked ? nil : .destructive) {
                            if blocked { Task { await unblock() } } else { confirmBlock = true }
                        } label: { Label(blocked ? "Unblock" : "Block", systemImage: "hand.raised") }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("More options for \(u.displayName)")
                }
            }
        }
        .reportSheet($report)
        .confirmationDialog("Block \(user?.displayName ?? "this member")?", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("Block", role: .destructive) { Task { await block() } }
        } message: {
            Text("They won't be able to see your profile or posts, message you or send you requests. They aren't told.")
        }
        .confirmationDialog("Remove this connection?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove connection", role: .destructive) { Task { await removeConnection() } }
        }
        .task { if user == nil { await load() } }
    }

    private func canSeeDetails(_ u: User) -> Bool { isMe || !u.isPrivate || connection?.status == "accepted" }

    private func header(_ u: User) -> some View {
        HStack(spacing: 16) {
            AvatarView(name: u.displayName, url: u.avatarUrl, size: 80)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(u.displayName).font(.title2.bold())
                    if u.isVerified { Image(systemName: "checkmark.seal.fill").foregroundStyle(.blue).accessibilityLabel("Verified") }
                }
                let type = Labels.label(Labels.userTypes, u.userType)
                if !type.isEmpty { Text(type).foregroundStyle(Color.subtle) }
                if let org = u.organizationName, !org.isEmpty { Text(org).foregroundStyle(Color.subtle) }
                if let loc = u.location, !loc.isEmpty { Label(loc, systemImage: "mappin").font(.footnote).foregroundStyle(Color.subtle) }
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func actions(_ u: User) -> some View {
        if blocked {
            Text("You blocked \(u.displayName).").foregroundStyle(Color.subtle)
        } else {
            connectionButton(u)
            Button { Task { await toggleFollow() } } label: {
                Label(relationship.isFollowing ? "Following" : "Follow", systemImage: relationship.isFollowing ? "checkmark" : "plus")
            }
            .disabled(busy)
            .accessibilityHint(relationship.isFollowing ? "Double-tap to unfollow" : "")
            Button { model.push(.chat(userId: u.id, name: u.displayName)) } label: {
                Label("Message", systemImage: "bubble.left")
            }
        }
    }

    @ViewBuilder private func connectionButton(_ u: User) -> some View {
        let me = model.me?.id ?? ""
        switch connection {
        case nil:
            Button { Task { await connect() } } label: { Label("Connect", systemImage: "person.badge.plus") }.disabled(busy)
        case let c? where c.status == "accepted":
            Button { confirmRemove = true } label: { Label("Connected", systemImage: "person.2.fill") }
                .accessibilityHint("Double-tap to remove the connection")
        case let c? where c.status == "pending" && c.receiverId == me:
            Button { Task { await respond(c, accept: true) } } label: { Label("Accept request", systemImage: "checkmark.circle") }.disabled(busy)
            Button(role: .destructive) { Task { await respond(c, accept: false) } } label: { Label("Decline request", systemImage: "xmark.circle") }.disabled(busy)
        case .some:
            Button { confirmRemove = true } label: { Label("Request sent", systemImage: "clock") }
                .accessibilityHint("Double-tap to cancel the request")
        }
    }

    private func load() async {
        do {
            let u = try await model.api.user(userId)
            if !isMe {
                relationship = (try? await model.api.relationship(userId)) ?? Relationship()
                connection = (try? await model.api.connectionStatus(userId)) ?? nil
                blocked = ((try? await model.api.blocks()) ?? []).contains { $0.targetId == userId }
                muted = ((try? await model.api.mutes()) ?? []).contains { $0.targetId == userId }
            }
            user = u
            error = nil
        } catch { self.error = errorText(error) }
    }

    private func act(_ success: String?, _ f: () async throws -> Void) async {
        busy = true
        defer { busy = false }
        do {
            try await f()
            if let success { model.show(success) }
        } catch { model.show(errorText(error)) }
    }

    private func connect() async {
        await act("Request sent") { connection = try await model.api.requestConnection(userId) }
    }
    private func respond(_ c: Connection, accept: Bool) async {
        await act(accept ? "Connected" : "Request declined") {
            try await model.api.respondConnection(c.id, accept: accept)
            connection = accept ? Connection(id: c.id, senderId: c.senderId, receiverId: c.receiverId, status: "accepted") : nil
            await model.refreshUnread()
        }
    }
    private func removeConnection() async {
        guard let c = connection else { return }
        await act("Connection removed") { try await model.api.removeConnection(c.id); connection = nil }
    }
    private func toggleFollow() async {
        await act(nil) {
            if relationship.isFollowing { try await model.api.unfollow(userId) } else { try await model.api.follow(userId) }
            relationship.isFollowing.toggle()
        }
    }
    private func toggleMute() async {
        await act(muted ? "Unmuted" : "Muted. You won't see their posts.") {
            if muted { try await model.api.unmute(userId) } else { try await model.api.mute(userId) }
            muted.toggle()
        }
    }
    private func block() async {
        await act("\(user?.displayName ?? "Member") is blocked") { try await model.api.block(userId); blocked = true }
    }
    private func unblock() async {
        await act("Unblocked") { try await model.api.unblock(userId); blocked = false }
    }
}

struct EditProfileView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var bio = ""
    @State private var location = ""
    @State private var organization = ""
    @State private var userType = ""
    @State private var categories: Set<String> = []
    @State private var isPrivate = false
    @State private var saving = false
    @State private var error: String?
    @State private var loaded = false

    var body: some View {
        Form {
            Section("Name") { TextField("Name", text: $name, prompt: Prompt.text("Name")).textContentType(.name) }
            Section("About you") {
                TextField("Bio", text: $bio, prompt: Prompt.text("Bio"), axis: .vertical).lineLimit(3...8)
                TextField("Location", text: $location, prompt: Prompt.text("Location")).textContentType(.addressCity)
                Picker("I am", selection: $userType) {
                    ForEach(Labels.userTypes) { Text($0.label).tag($0.key) }
                }
                if userType == "ngo" || userType == "service_provider" {
                    TextField("Organisation name", text: $organization, prompt: Prompt.text("Organisation name")).textContentType(.organizationName)
                }
            }
            Section("Communities (optional)") {
                ForEach(Labels.disabilityCategories) { c in
                    Toggle(c.label, isOn: Binding(
                        get: { categories.contains(c.key) },
                        set: { on in if on { categories.insert(c.key) } else { categories.remove(c.key) } }))
                }
            }
            Section {
                Toggle("Private profile", isOn: $isPrivate)
            } footer: { FootnoteText("Only your connections see your bio and communities.") }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle("Edit profile")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(saving ? "Saving…" : "Save") { Task { await save() } }
                    .disabled(saving || name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear {
            guard !loaded, let me = model.me else { return }
            loaded = true
            name = me.name; bio = me.bio ?? ""; location = me.location ?? ""
            organization = me.organizationName ?? ""; userType = me.userType ?? "individual_disabled"
            categories = Set(me.disabilityCategories); isPrivate = me.isPrivate
        }
    }

    private func save() async {
        saving = true; error = nil
        do {
            let u = try await model.api.updateMe(UserUpdate(
                name: name.trimmingCharacters(in: .whitespaces), bio: bio, location: location,
                organizationName: organization, isPrivate: isPrivate, userType: userType,
                disabilityCategories: Labels.disabilityCategories.map(\.key).filter { categories.contains($0) }))
            model.updateMe(u)
            model.show("Profile saved")
            dismiss()
        } catch { self.error = errorText(error) }
        saving = false
    }
}

struct PersonRow: View {
    let user: User
    var body: some View {
        HStack(spacing: 12) {
            AvatarView(name: user.displayName, url: user.avatarUrl, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(user.displayName).font(.headline)
                let type = Labels.label(Labels.userTypes, user.userType)
                if !type.isEmpty { Text(type).font(.subheadline).foregroundStyle(Color.subtle) }
                if let loc = user.location, !loc.isEmpty { Text(loc).font(.footnote).foregroundStyle(Color.subtle) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct SearchPeopleView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var results: [User] = []
    @State private var suggestions: [User] = []
    @State private var searching = false
    @State private var error: String?

    var body: some View {
        List {
            if let error { Text(error).foregroundStyle(.red) }
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                Section("Suggested for you") {
                    if suggestions.isEmpty { Text("Search by name, organisation or location.").foregroundStyle(Color.subtle) }
                    ForEach(suggestions) { u in Button { model.push(.profile(u.id)) } label: { PersonRow(user: u) }.buttonStyle(.plain) }
                }
            } else {
                Section {
                    if searching { ProgressView() }
                    else if results.isEmpty { Text("No members found.").foregroundStyle(Color.subtle) }
                    ForEach(results) { u in Button { model.push(.profile(u.id)) } label: { PersonRow(user: u) }.buttonStyle(.plain) }
                } header: {
                    SectionTitle(searching ? "Searching…" : "\(results.count) member\(results.count == 1 ? "" : "s") found")
                }
            }
        }
        .navigationTitle("Find people")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search members")
        .task { suggestions = (try? await model.api.recommendations(limit: 15)) ?? [] }
        .task(id: query) {
            let q = query.trimmingCharacters(in: .whitespaces)
            guard !q.isEmpty else { results = []; return }
            searching = true
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            do { results = try await model.api.searchUsers(q); error = nil } catch { self.error = errorText(error) }
            searching = false
        }
    }
}

struct NetworkView: View {
    @Environment(AppModel.self) private var model
    enum Section: String, CaseIterable { case requests = "Requests", connections = "Connections", suggestions = "Suggestions" }
    @State private var section: Section = .requests
    @State private var pending: [Connection] = []
    @State private var connections: [Connection] = []
    @State private var suggestions: [User] = []
    @State private var loaded = false
    @State private var error: String?
    @State private var removing: Connection?

    private var me: String { model.me?.id ?? "" }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Show", selection: $section) {
                ForEach(Section.allCases, id: \.self) { s in
                    Text(s == .requests && incoming.count > 0 ? "Requests (\(incoming.count))" : s.rawValue).tag(s)
                }
            }
            .pickerStyle(.segmented)
            .padding()
            if let error, !loaded {
                ErrorStateView(message: error) { await load() }
            } else if !loaded {
                ProgressView().frame(maxHeight: .infinity)
            } else {
                List { content }
                    .refreshable { await load() }
            }
        }
        .navigationTitle("My network")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { model.push(.search) } label: { Image(systemName: "person.badge.plus") }.accessibilityLabel("Find people")
            }
        }
        .confirmationDialog("Remove this connection?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
            Button("Remove connection", role: .destructive) {
                if let c = removing { Task { await run("Connection removed") { try await model.api.removeConnection(c.id) } } }
            }
        }
        .task { if !loaded { await load(); if incoming.isEmpty { section = .connections } } }
    }

    private var incoming: [Connection] { pending.filter { $0.receiverId == me && $0.status == "pending" } }
    private var outgoing: [Connection] { pending.filter { $0.senderId == me && $0.status == "pending" } }

    @ViewBuilder private var content: some View {
        switch section {
        case .requests:
            SwiftUI.Section("Waiting for you") {
                if incoming.isEmpty { Text("No new requests.").foregroundStyle(Color.subtle) }
                ForEach(incoming) { c in
                    VStack(alignment: .leading, spacing: 8) {
                        Button(c.otherName(me)) { model.push(.profile(c.otherId(me))) }.font(.headline).buttonStyle(.plain)
                        HStack {
                            Button("Accept") { Task { await run("Connected") { try await model.api.respondConnection(c.id, accept: true) } } }
                                .buttonStyle(.borderedProminent)
                                .accessibilityLabel("Accept \(c.otherName(me))")
                            Button("Decline") { Task { await run("Declined") { try await model.api.respondConnection(c.id, accept: false) } } }
                                .buttonStyle(.bordered)
                                .accessibilityLabel("Decline \(c.otherName(me))")
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            if !outgoing.isEmpty {
                SwiftUI.Section("Sent by you") {
                    ForEach(outgoing) { c in
                        HStack {
                            Button(c.otherName(me)) { model.push(.profile(c.otherId(me))) }.buttonStyle(.plain)
                            Spacer()
                            Button("Cancel") { Task { await run("Request cancelled") { try await model.api.removeConnection(c.id) } } }
                                .buttonStyle(.bordered)
                                .accessibilityLabel("Cancel request to \(c.otherName(me))")
                        }
                    }
                }
            }
        case .connections:
            if connections.isEmpty { Text("No connections yet. Try Suggestions or Find people.").foregroundStyle(Color.subtle) }
            ForEach(connections) { c in
                HStack {
                    Button { model.push(.profile(c.otherId(me))) } label: {
                        HStack { AvatarView(name: c.otherName(me), size: 40); Text(c.otherName(me)) }
                    }.buttonStyle(.plain)
                    Spacer()
                    Button { model.push(.chat(userId: c.otherId(me), name: c.otherName(me))) } label: {
                        Image(systemName: "bubble.left").frame(width: 44, height: 44)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Message \(c.otherName(me))")
                }
                .swipeActions {
                    Button("Remove", role: .destructive) { removing = c }
                }
                .accessibilityAction(named: "Remove connection") { removing = c }
            }
        case .suggestions:
            if suggestions.isEmpty { Text("No suggestions right now.").foregroundStyle(Color.subtle) }
            ForEach(suggestions) { u in
                HStack {
                    Button { model.push(.profile(u.id)) } label: { PersonRow(user: u) }.buttonStyle(.plain)
                    Spacer()
                    Button("Connect") {
                        Task { await run("Request sent") { _ = try await model.api.requestConnection(u.id) } }
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Connect with \(u.displayName)")
                }
            }
        }
    }

    private func load() async {
        do {
            async let p = model.api.pendingConnections()
            async let c = model.api.connections()
            pending = try await p
            connections = try await c.filter { $0.status == "accepted" }
            suggestions = (try? await model.api.recommendations(limit: 15)) ?? []
            loaded = true
            error = nil
        } catch { self.error = errorText(error) }
    }

    private func run(_ success: String, _ f: () async throws -> Void) async {
        do {
            try await f()
            model.show(success)
            await load()
            await model.refreshUnread()
        } catch { model.show(errorText(error)) }
    }
}
