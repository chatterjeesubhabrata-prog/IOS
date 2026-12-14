import SwiftUI

struct MessagesHomeView: View {
    @Environment(AppModel.self) private var model
    @State private var showGroups = false

    var body: some View {
        VStack(spacing: 0) {
            Picker("Show", selection: $showGroups) {
                Text("Chats").tag(false)
                Text("Groups").tag(true)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal).padding(.vertical, 8)
            if showGroups { GroupsList() } else { ConversationsList() }
        }
        .navigationTitle("Messages")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { model.push(.newGroup) } label: { Image(systemName: "person.3.sequence") }
                    .accessibilityLabel("New group chat")
            }
        }
    }
}

struct ConversationsList: View {
    @Environment(AppModel.self) private var model
    @State private var items: [Conversation]?
    @State private var error: String?

    var body: some View {
        Loadable(value: items, error: error, retry: load) { list in
            List {
                if list.isEmpty {
                    ContentUnavailableView("No messages yet", systemImage: "bubble.left.and.bubble.right",
                                           description: Text("Open a connection's profile and tap Message."))
                }
                ForEach(list) { c in
                    Button { model.push(.chat(userId: c.userId, name: c.userName)) } label: { row(c) }
                        .buttonStyle(.plain)
                }
            }
            .listStyle(.plain)
            .refreshable { await load() }
        }
        .task { await load() }
        .onReceive(model.realtime.events) { e in
            switch e {
            case .newMessage, .messageStatus: Task { await load() }
            default: break
            }
        }
    }

    private func row(_ c: Conversation) -> some View {
        let online = model.realtime.online.contains(c.userId)
        let mine = c.lastSenderId == model.me?.id
        return HStack(spacing: 12) {
            AvatarView(name: c.userName, size: 48)
                .overlay(alignment: .bottomTrailing) {
                    if online { Circle().fill(.green).frame(width: 14, height: 14).overlay(Circle().stroke(Color(.systemBackground), lineWidth: 2)) }
                }
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(c.userName.isEmpty ? "Member" : c.userName).font(c.unreadCount > 0 ? .headline : .body)
                    Spacer()
                    Text(TimeText.ago(c.lastMessageTime)).font(.caption).foregroundStyle(Color.subtle)
                }
                HStack {
                    Text((mine ? "You: " : "") + c.lastMessage).lineLimit(2).font(.subheadline).foregroundStyle(Color.subtle)
                    Spacer()
                    if c.unreadCount > 0 {
                        Text("\(c.unreadCount)").font(.caption.bold()).foregroundStyle(.white)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Color.accentColor, in: Capsule())
                    }
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([
            c.userName,
            online ? "online" : nil,
            c.unreadCount > 0 ? "\(c.unreadCount) unread" : nil,
            (mine ? "You: " : "") + c.lastMessage,
            TimeText.agoLong(c.lastMessageTime),
        ].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
    }

    private func load() async {
        do { items = try await model.api.conversations(); error = nil } catch { if items == nil { self.error = errorText(error) } }
    }
}

/// Ticks under my messages: one (sent), two grey (delivered), two blue (read).
struct Ticks: View {
    let status: String
    var body: some View {
        Group {
            switch status {
            case "read": Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(red: 0.0, green: 0.36, blue: 0.75))
            case "delivered": Image(systemName: "checkmark.circle")
            default: Image(systemName: "checkmark")
            }
        }
        .font(.caption2)
        .accessibilityLabel(status == "read" ? "Read" : status == "delivered" ? "Delivered" : "Sent")
    }
}

struct Bubble: View {
    let content: String
    let mine: Bool
    var senderName: String? = nil
    var time: String?
    var status: String? = nil
    var reply: ReplyPreview? = nil
    let onReply: () -> Void
    let onReport: (() -> Void)?

    var body: some View {
        HStack {
            if mine { Spacer(minLength: 48) }
            VStack(alignment: .leading, spacing: 4) {
                if let senderName, !mine { Text(senderName).font(.caption.bold()).foregroundStyle(Color.subtle) }
                if let reply {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(reply.senderName ?? "Message").font(.caption.bold())
                        Text(reply.content).font(.caption).lineLimit(2)
                    }
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                }
                Text(RichText.attributed(content)).textSelection(.enabled)
                HStack(spacing: 4) {
                    Text(TimeText.clock(time)).font(.caption2)
                    if mine, let status { Ticks(status: status) }
                }
                .foregroundStyle(mine ? Color.white.opacity(0.9) : Color.secondary)
            }
            .padding(10)
            .foregroundStyle(mine ? Color.white : Color.primary)
            .background(mine ? Color.accentColor : Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
            .contextMenu {
                Button { onReply() } label: { Label("Reply", systemImage: "arrowshape.turn.up.left") }
                Button { UIPasteboard.general.string = content } label: { Label("Copy", systemImage: "doc.on.doc") }
                if let onReport { Button(role: .destructive) { onReport() } label: { Label("Report message", systemImage: "flag") } }
            }
            if !mine { Spacer(minLength: 48) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(a11yLabel)
        .accessibilityAction(named: "Reply") { onReply() }
        .accessibilityAction(named: "Copy") { UIPasteboard.general.string = content }
        .accessibilityActions { if let onReport { Button("Report message") { onReport() } } }
    }

    private var a11yLabel: String {
        var parts: [String] = [mine ? "You" : (senderName ?? "Them")]
        if let reply { parts.append("replying to \(reply.senderName ?? "a message"): \(reply.content)") }
        parts.append(content)
        parts.append(TimeText.clock(time))
        if mine, let status { parts.append(status == "read" ? "read" : status == "delivered" ? "delivered" : "sent") }
        return parts.joined(separator: ", ")
    }
}

struct ChatView: View {
    @Environment(AppModel.self) private var model
    let peerId: String
    let peerName: String
    @State private var messages: [ChatMessage]?
    @State private var error: String?
    @State private var draft = ""
    @State private var replyTo: ChatMessage?
    @State private var sending = false
    @State private var report: ReportTarget?
    @State private var confirmBlock = false
    @State private var typingSent = false
    @State private var typingTask: Task<Void, Never>?

    private var me: String { model.me?.id ?? "" }
    private var status: String {
        if model.realtime.typing[peerId] == true { return "typing…" }
        return model.realtime.online.contains(peerId) ? "online" : ""
    }

    var body: some View {
        Loadable(value: messages, error: error, retry: load) { list in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        if list.isEmpty {
                            Text("Say hello to \(peerName).").foregroundStyle(Color.subtle).padding(.top, 40)
                        }
                        ForEach(list) { m in
                            Bubble(content: m.content, mine: m.senderId == me, time: m.createdAt, status: m.status, reply: m.replyTo,
                                   onReply: { replyTo = m },
                                   onReport: m.senderId == me ? nil : {
                                       report = ReportTarget(kind: "message", id: m.id, ownerId: m.senderId, ownerName: peerName, excerpt: m.content)
                                   })
                                .id(m.id)
                        }
                    }
                    .padding()
                }
                .defaultScrollAnchor(.bottom)
                .onChange(of: list.count) { _, _ in
                    if let last = list.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    if let r = replyTo {
                        HStack {
                            VStack(alignment: .leading) {
                                Text("Replying to \(r.senderId == me ? "yourself" : peerName)").font(.caption.bold())
                                Text(r.content).font(.caption).lineLimit(1)
                            }
                            Spacer()
                            Button { replyTo = nil } label: { Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44) }
                                .accessibilityLabel("Cancel reply")
                        }
                        .padding(.horizontal).background(.bar)
                    }
                    Composer(placeholder: "Message", text: $draft, sending: sending, onChange: typed) { Task { await send() } }
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Button { model.push(.profile(peerId)) } label: {
                    VStack(spacing: 0) {
                        Text(peerName).font(.headline)
                        if !status.isEmpty { Text(status).font(.caption).foregroundStyle(Color.subtle) }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(peerName)\(status.isEmpty ? "" : ", \(status)")")
                .accessibilityHint("Opens their profile")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { model.push(.profile(peerId)) } label: { Label("View profile", systemImage: "person") }
                    Button(role: .destructive) { report = ReportTarget(kind: "member", id: peerId, ownerId: peerId, ownerName: peerName) } label: {
                        Label("Report", systemImage: "flag")
                    }
                    Button(role: .destructive) { confirmBlock = true } label: { Label("Block", systemImage: "hand.raised") }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel("Chat options")
            }
        }
        .reportSheet($report)
        .confirmationDialog("Block \(peerName)?", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("Block", role: .destructive) {
                Task {
                    do { try await model.api.block(peerId); model.show("\(peerName) is blocked") } catch { model.show(errorText(error)) }
                }
            }
        } message: { Text("They won't be able to message you or see your profile.") }
        .task { await load() }
        .onDisappear { if typingSent { model.realtime.sendTyping(to: peerId, false) } }
        .onReceive(model.realtime.events) { handle($0) }
    }

    private func load() async {
        do {
            messages = try await model.api.messages(with: peerId)
            error = nil
            model.realtime.sendRead(peerId: peerId)
            model.scheduleUnreadRefresh(after: 0.8)
        } catch { if messages == nil { self.error = errorText(error) } }
    }

    private func handle(_ e: RealtimeEvent) {
        switch e {
        case .newMessage(let m):
            let incoming = m.senderId == peerId && m.recipientId == me
            let outgoing = m.senderId == me && m.recipientId == peerId
            guard incoming || outgoing, messages?.contains(where: { $0.id == m.id }) == false else { return }
            messages?.append(m)
            if incoming {
                model.realtime.sendRead(peerId: peerId)
                if UIAccessibility.isVoiceOverRunning {
                    UIAccessibility.post(notification: .announcement, argument: "\(peerName): \(m.content)")
                }
            }
        case .messageStatus(let status, let ids, let peer):
            guard peer == nil || peer == peerId else { return }
            let set = Set(ids)
            messages = messages?.map { m in
                guard m.senderId == me, set.contains(m.id) || (status == "read" && set.isEmpty) else { return m }
                var c = m
                if c.status != "read" { c.status = status }
                return c
            }
        default: break
        }
    }

    private func typed(_ text: String) {
        let active = !text.isEmpty
        if active != typingSent { typingSent = active; model.realtime.sendTyping(to: peerId, active) }
        typingTask?.cancel()
        if active {
            typingTask = Task {
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled else { return }
                typingSent = false
                model.realtime.sendTyping(to: peerId, false)
            }
        }
    }

    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        sending = true
        defer { sending = false }
        do {
            let m = try await model.api.sendMessage(SendMessageRequest(recipientId: peerId, content: text, replyToId: replyTo?.id))
            draft = ""
            replyTo = nil
            if messages?.contains(where: { $0.id == m.id }) == false { messages?.append(m) }
        } catch { model.show(errorText(error)) }
    }
}

struct GroupsList: View {
    @Environment(AppModel.self) private var model
    @State private var groups: [ChatGroup]?
    @State private var error: String?

    var body: some View {
        Loadable(value: groups, error: error, retry: load) { list in
            List {
                if list.isEmpty {
                    ContentUnavailableView("No group chats", systemImage: "person.3", description: Text("Start one with several of your connections."))
                    Button("New group chat") { model.push(.newGroup) }
                }
                ForEach(list) { g in
                    Button { model.push(.group(g.id)) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "person.3.fill").frame(width: 48, height: 48)
                                .background(Color.secondary.opacity(0.15), in: Circle())
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(g.name).font(g.unreadCount > 0 ? .headline : .body)
                                    Spacer()
                                    Text(TimeText.ago(g.lastMessageTime)).font(.caption).foregroundStyle(Color.subtle)
                                }
                                Text([g.lastSenderName, g.lastMessage].compactMap { $0 }.joined(separator: ": "))
                                    .font(.subheadline).foregroundStyle(Color.subtle).lineLimit(2)
                            }
                            if g.unreadCount > 0 {
                                Text("\(g.unreadCount)").font(.caption.bold()).foregroundStyle(.white)
                                    .padding(.horizontal, 7).padding(.vertical, 3)
                                    .background(Color.accentColor, in: Capsule())
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                    .buttonStyle(.plain)
                }
            }
            .listStyle(.plain)
            .refreshable { await load() }
        }
        .task { await load() }
        .onReceive(model.realtime.events) { e in
            switch e {
            case .newGroupMessage, .groupUpdated: Task { await load() }
            default: break
            }
        }
    }

    private func load() async {
        do { groups = try await model.api.groups(); error = nil } catch { if groups == nil { self.error = errorText(error) } }
    }
}

struct GroupsView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        GroupsList()
            .navigationTitle("Group chats")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { model.push(.newGroup) } label: { Image(systemName: "plus") }.accessibilityLabel("New group chat")
                }
            }
    }
}

struct GroupChatView: View {
    @Environment(AppModel.self) private var model
    let groupId: String
    @State private var group: ChatGroup?
    @State private var messages: [GroupMessage]?
    @State private var error: String?
    @State private var draft = ""
    @State private var replyTo: GroupMessage?
    @State private var sending = false
    @State private var report: ReportTarget?
    @State private var showInfo = false

    private var me: String { model.me?.id ?? "" }

    var body: some View {
        Loadable(value: messages, error: error, retry: load) { list in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(list) { m in
                            if m.isSystem {
                                Text(m.content).font(.footnote).foregroundStyle(Color.subtle).multilineTextAlignment(.center).padding(.vertical, 4)
                            } else {
                                Bubble(content: m.content, mine: m.senderId == me, senderName: m.senderName, time: m.createdAt,
                                       status: m.status, reply: m.replyTo, onReply: { replyTo = m },
                                       onReport: m.senderId == me ? nil : {
                                           report = ReportTarget(kind: "message", id: m.id, ownerId: m.senderId, ownerName: m.senderName, excerpt: m.content)
                                       })
                                    .id(m.id)
                            }
                        }
                    }
                    .padding()
                }
                .defaultScrollAnchor(.bottom)
                .onChange(of: list.count) { _, _ in
                    if let last = list.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    if let r = replyTo {
                        HStack {
                            Text("Replying to \(r.senderName): \(r.content)").font(.caption).lineLimit(1)
                            Spacer()
                            Button { replyTo = nil } label: { Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44) }
                                .accessibilityLabel("Cancel reply")
                        }
                        .padding(.horizontal).background(.bar)
                    }
                    Composer(placeholder: "Message the group", text: $draft, sending: sending) { Task { await send() } }
                }
            }
        }
        .navigationTitle(group?.name ?? "Group")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showInfo = true } label: { Image(systemName: "info.circle") }.accessibilityLabel("Group details")
            }
        }
        .sheet(isPresented: $showInfo) {
            if let group { GroupInfoView(group: group) { updated in self.group = updated } }
        }
        .reportSheet($report)
        .task { await load() }
        .onReceive(model.realtime.events) { handle($0) }
    }

    private func load() async {
        do {
            async let g = model.api.group(groupId)
            async let m = model.api.groupMessages(groupId)
            group = try await g
            messages = try await m
            error = nil
            model.realtime.sendGroupRead(groupId: groupId)
            model.scheduleUnreadRefresh(after: 0.8)
        } catch { if messages == nil { self.error = errorText(error) } }
    }

    private func handle(_ e: RealtimeEvent) {
        switch e {
        case .newGroupMessage(let m) where m.groupId == groupId:
            guard messages?.contains(where: { $0.id == m.id }) == false else { return }
            messages?.append(m)
            if m.senderId != me {
                model.realtime.sendGroupRead(groupId: groupId)
                if UIAccessibility.isVoiceOverRunning {
                    UIAccessibility.post(notification: .announcement, argument: "\(m.senderName): \(m.content)")
                }
            }
        case .groupReceipt(let kind, let gid, let ids, let uid) where gid == groupId:
            let set = Set(ids)
            messages = messages?.map { m in
                guard m.senderId == me, set.contains(m.id) else { return m }
                var c = m
                if kind == "read", !c.readBy.contains(uid) { c.readBy.append(uid) }
                if !c.deliveredTo.contains(uid) { c.deliveredTo.append(uid) }
                let recipients = Set(c.recipientIds)
                if !recipients.isEmpty && recipients.isSubset(of: Set(c.readBy)) { c.status = "read" }
                else if !recipients.isEmpty && recipients.isSubset(of: Set(c.deliveredTo)) && c.status != "read" { c.status = "delivered" }
                return c
            }
        case .groupUpdated(let gid) where gid == groupId:
            Task { group = try? await model.api.group(groupId) }
        default: break
        }
    }

    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        sending = true
        defer { sending = false }
        do {
            let m = try await model.api.sendGroupMessage(groupId, GroupMessageRequest(content: text, replyToId: replyTo?.id))
            draft = ""
            replyTo = nil
            if messages?.contains(where: { $0.id == m.id }) == false { messages?.append(m) }
        } catch { model.show(errorText(error)) }
    }
}

struct GroupInfoView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var group: ChatGroup
    let onChange: (ChatGroup) -> Void
    @State private var name = ""
    @State private var adding = false
    @State private var removing: GroupMember?
    @State private var confirmLeave = false

    private var me: String { model.me?.id ?? "" }
    private var iAmAdmin: Bool { group.adminIds.contains(me) || group.createdBy == me }

    var body: some View {
        NavigationStack {
            Form {
                if iAmAdmin {
                    Section("Group name") {
                        TextField("Group name", text: $name, prompt: Prompt.text("Group name"))
                        Button("Save name") { Task { await rename() } }
                            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || name == group.name)
                    }
                }
                Section("\(group.members.count) members") {
                    ForEach(group.members) { m in
                        HStack {
                            Text(m.name.isEmpty ? "Member" : m.name)
                            if m.isAdmin { Chip(text: "Admin") }
                            Spacer()
                            if iAmAdmin && m.id != me {
                                Button("Remove") { removing = m }
                                    .buttonStyle(.borderless)
                                    .foregroundStyle(.red)
                                    .accessibilityLabel("Remove \(m.name)")
                            }
                        }
                    }
                    if iAmAdmin { Button { adding = true } label: { Label("Add members", systemImage: "person.badge.plus") } }
                }
                Section {
                    Button("Leave group", role: .destructive) { confirmLeave = true }
                }
            }
            .navigationTitle(group.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { name = group.name }
            .sheet(isPresented: $adding) {
                ConnectionPicker(title: "Add members", exclude: Set(group.members.map(\.id))) { ids in
                    Task {
                        do { group = try await model.api.addGroupMembers(group.id, ids); onChange(group) } catch { model.show(errorText(error)) }
                    }
                }
            }
            .confirmationDialog("Remove \(removing?.name ?? "member")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
                Button("Remove", role: .destructive) {
                    if let m = removing {
                        Task {
                            do {
                                try await model.api.removeGroupMember(group.id, m.id)
                                group.members.removeAll { $0.id == m.id }
                                onChange(group)
                            } catch { model.show(errorText(error)) }
                        }
                    }
                }
            }
            .confirmationDialog("Leave this group?", isPresented: $confirmLeave, titleVisibility: .visible) {
                Button("Leave group", role: .destructive) {
                    Task {
                        do {
                            try await model.api.removeGroupMember(group.id, me)
                            dismiss()
                            _ = model.paths[model.selectedTab]?.popLast()
                            model.show("You left the group")
                        } catch { model.show(errorText(error)) }
                    }
                }
            } message: { Text("You won't get messages from this group any more.") }
        }
    }

    private func rename() async {
        do { group = try await model.api.renameGroup(group.id, name: name.trimmingCharacters(in: .whitespaces)); onChange(group); model.show("Name saved") }
        catch { model.show(errorText(error)) }
    }
}

struct PickPerson: Identifiable, Hashable { let id: String; let name: String }

/// Choose several of my connections.
struct ConnectionPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let title: String
    var exclude: Set<String> = []
    let onDone: ([String]) -> Void
    @State private var people: [PickPerson] = []
    @State private var selected: Set<String> = []
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            List {
                if loaded && people.isEmpty { Text("No connections to add.").foregroundStyle(Color.subtle) }
                ForEach(people) { p in
                    Button {
                        if selected.contains(p.id) { selected.remove(p.id) } else { selected.insert(p.id) }
                    } label: {
                        HStack {
                            AvatarView(name: p.name, size: 36)
                            Text(p.name)
                            Spacer()
                            if selected.contains(p.id) { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected.contains(p.id) ? .isSelected : [])
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add (\(selected.count))") { onDone(Array(selected)); dismiss() }.disabled(selected.isEmpty)
                }
            }
            .task {
                let me = model.me?.id ?? ""
                let list = (try? await model.api.connections()) ?? []
                people = list.filter { $0.status == "accepted" && !exclude.contains($0.otherId(me)) }
                    .map { PickPerson(id: $0.otherId(me), name: $0.otherName(me)) }
                loaded = true
            }
        }
    }
}

struct NewGroupView: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var members: [String] = []
    @State private var picking = false
    @State private var creating = false
    @State private var error: String?

    var body: some View {
        Form {
            Section("Group name") { TextField("For example: Book club", text: $name, prompt: Prompt.text("For example: Book club")) }
            Section {
                Button { picking = true } label: {
                    Label(members.isEmpty ? "Choose members" : "\(members.count) member\(members.count == 1 ? "" : "s") chosen", systemImage: "person.badge.plus")
                }
            } footer: { FootnoteText("You can add connections only.") }
            if let error { Text(error).foregroundStyle(.red) }
            Button(creating ? "Creating…" : "Create group") { Task { await create() } }
                .disabled(creating || members.isEmpty || name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .navigationTitle("New group chat")
        .sheet(isPresented: $picking) {
            ConnectionPicker(title: "Choose members") { members = $0 }
        }
    }

    private func create() async {
        creating = true; error = nil
        do {
            let g = try await model.api.createGroup(GroupCreateRequest(name: name.trimmingCharacters(in: .whitespaces), memberIds: members))
            _ = model.paths[model.selectedTab]?.popLast()
            model.push(.group(g.id))
        } catch { self.error = errorText(error) }
        creating = false
    }
}
