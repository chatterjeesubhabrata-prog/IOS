import SwiftUI

// MARK: - Forums

struct ForumsView: View {
    @Environment(AppModel.self) private var model
    @State private var category = ""
    @State private var query = ""
    @State private var items: [ForumPost]?
    @State private var error: String?
    @State private var creating = false

    var body: some View {
        Loadable(value: items, error: error, retry: load) { list in
            List {
                Picker("Topic", selection: $category) {
                    Text("All topics").tag("")
                    ForEach(Labels.forumCategories) { Text($0.label).tag($0.key) }
                }
                if list.isEmpty { Text("No discussions found.").foregroundStyle(Color.subtle) }
                ForEach(list) { f in
                    Button { model.push(.forum(f.id)) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(f.title).font(.headline)
                            Text(RichText.plain(f.content)).font(.subheadline).foregroundStyle(Color.subtle).lineLimit(2)
                            HStack(spacing: 12) {
                                Chip(text: Labels.label(Labels.forumCategories, f.category))
                                Text("by \(f.authorName)")
                                Label("\(f.likes)", systemImage: "heart").accessibilityLabel("\(f.likes) likes")
                                Label("\(f.commentsCount)", systemImage: "bubble.left").accessibilityLabel("\(f.commentsCount) replies")
                            }
                            .font(.caption).foregroundStyle(Color.subtle)
                        }
                        .padding(.vertical, 4)
                        .accessibilityElement(children: .combine)
                    }
                    .buttonStyle(.plain)
                }
            }
            .refreshable { await load() }
        }
        .navigationTitle("Forums")
        .searchable(text: $query, prompt: "Search discussions")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { creating = true } label: { Image(systemName: "plus") }.accessibilityLabel("Start a discussion")
            }
        }
        .sheet(isPresented: $creating) { CreateForumView { f in items?.insert(f, at: 0) } }
        .task(id: "\(category)|\(query)") {
            if !query.isEmpty { try? await Task.sleep(for: .milliseconds(350)) }
            guard !Task.isCancelled else { return }
            await load()
        }
    }

    private func load() async {
        do {
            items = try await model.api.forums(category: category.isEmpty ? nil : category, search: query.isEmpty ? nil : query)
            error = nil
        } catch { if items == nil { self.error = errorText(error) } }
    }
}

struct ForumDetailView: View {
    @Environment(AppModel.self) private var model
    let forumId: String
    @State private var forum: ForumPost?
    @State private var comments: [ForumComment] = []
    @State private var error: String?
    @State private var draft = ""
    @State private var replyTo: ForumComment?
    @State private var sending = false
    @State private var report: ReportTarget?

    var body: some View {
        Loadable(value: forum, error: error, retry: load) { f in
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(f.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        HStack {
                            Chip(text: Labels.label(Labels.forumCategories, f.category))
                            Button("by \(f.authorName)") { model.push(.profile(f.authorId)) }.buttonStyle(.plain)
                            Text(TimeText.ago(f.createdAt)).accessibilityLabel(TimeText.agoLong(f.createdAt))
                        }
                        .font(.caption).foregroundStyle(Color.subtle)
                        Text(RichText.attributed(RichText.plain(f.content), mentions: RichText.mentions(f.content)))
                        if !f.tags.isEmpty { Text(f.tags.map { "#\($0)" }.joined(separator: " ")).font(.footnote).foregroundStyle(Color.subtle) }
                        HStack {
                            Button { Task { await like() } } label: { Label("\(f.likes) Like", systemImage: "heart") }
                                .accessibilityLabel("Like, \(f.likes) likes")
                            Spacer()
                            if f.authorId != model.me?.id {
                                Button(role: .destructive) {
                                    report = ReportTarget(kind: "forum", id: f.id, ownerId: f.authorId, ownerName: f.authorName, excerpt: f.title + " " + f.content)
                                } label: { Label("Report", systemImage: "flag") }
                            }
                        }
                        .buttonStyle(.borderless)
                    }
                }
                Section("\(comments.count) repl\(comments.count == 1 ? "y" : "ies")") {
                    ForEach(comments) { c in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Button(c.authorName) { model.push(.profile(c.authorId)) }.font(.subheadline.bold()).buttonStyle(.plain)
                                if let to = c.replyToName { Text("replying to \(to)").font(.caption).foregroundStyle(Color.subtle) }
                                Spacer()
                                Text(TimeText.ago(c.createdAt)).font(.caption).foregroundStyle(Color.subtle)
                                    .accessibilityLabel(TimeText.agoLong(c.createdAt))
                            }
                            Text(RichText.plain(c.content))
                            HStack(spacing: 16) {
                                Button("Reply") { replyTo = c }.accessibilityLabel("Reply to \(c.authorName)")
                                if c.authorId != model.me?.id {
                                    Button("Report") {
                                        report = ReportTarget(kind: "comment", id: c.id, ownerId: c.authorId, ownerName: c.authorName, excerpt: c.content)
                                    }
                                    .accessibilityLabel("Report reply by \(c.authorName)")
                                }
                            }
                            .font(.footnote).buttonStyle(.borderless)
                        }
                        .padding(.leading, c.parentId == nil ? 0 : 20)
                    }
                }
            }
            .refreshable { await load() }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    if let r = replyTo {
                        HStack {
                            Text("Replying to \(r.authorName)").font(.footnote)
                            Spacer()
                            Button("Cancel reply") { replyTo = nil }.font(.footnote)
                        }
                        .padding(.horizontal).padding(.top, 6).background(.bar)
                    }
                    Composer(placeholder: "Write a reply", text: $draft, sending: sending) { Task { await send() } }
                }
            }
        }
        .navigationTitle("Discussion")
        .navigationBarTitleDisplayMode(.inline)
        .reportSheet($report)
        .task { if forum == nil { await load() } }
    }

    private func load() async {
        do {
            async let f = model.api.forum(forumId)
            async let c = model.api.forumComments(forumId)
            forum = try await f
            comments = (try? await c) ?? []
            error = nil
        } catch { self.error = errorText(error) }
    }

    private func like() async {
        do { try await model.api.likeForum(forumId); forum = try? await model.api.forum(forumId) } catch { model.show(errorText(error)) }
    }

    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        sending = true
        defer { sending = false }
        do {
            _ = try await model.api.addForumComment(forumId, ForumCommentRequest(content: text, parentId: replyTo?.id))
            draft = ""; replyTo = nil
            comments = (try? await model.api.forumComments(forumId)) ?? comments
            UIAccessibility.post(notification: .announcement, argument: "Reply posted")
        } catch { model.show(errorText(error)) }
    }
}

struct CreateForumView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let onCreated: (ForumPost) -> Void
    @State private var title = ""
    @State private var content = ""
    @State private var category = "general"
    @State private var tags = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                TextField("Title", text: $title, prompt: Prompt.text("Title"))
                Picker("Topic", selection: $category) { ForEach(Labels.forumCategories) { Text($0.label).tag($0.key) } }
                Section("Your question or idea") { TextField("Write here", text: $content, prompt: Prompt.text("Write here"), axis: .vertical).lineLimit(5...14) }
                Section { TextField("Tags, separated by commas", text: $tags, prompt: Prompt.text("Tags, separated by commas")) } footer: { FootnoteText("Optional, for example: wheelchair, transport") }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("New discussion")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "Posting…" : "Post") { Task { await create() } }
                        .disabled(busy || title.trimmingCharacters(in: .whitespaces).isEmpty || content.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func create() async {
        busy = true; error = nil
        let tagList = tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        do {
            let f = try await model.api.createForumPost(ForumPostRequest(title: title.trimmingCharacters(in: .whitespaces), content: RichText.toHTML(content), category: category, tags: tagList))
            onCreated(f); model.show("Discussion posted"); dismiss()
        } catch { self.error = errorText(error) }
        busy = false
    }
}

// MARK: - Events

struct EventsView: View {
    @Environment(AppModel.self) private var model
    @State private var type = ""
    @State private var items: [EventItem]?
    @State private var error: String?
    @State private var creating = false

    var body: some View {
        Loadable(value: items, error: error, retry: load) { list in
            List {
                Picker("Type", selection: $type) {
                    Text("All events").tag("")
                    ForEach(Labels.eventTypes) { Text($0.label).tag($0.key) }
                }
                if list.isEmpty { Text("No upcoming events.").foregroundStyle(Color.subtle) }
                ForEach(list) { e in EventRow(event: e) }
            }
            .refreshable { await load() }
        }
        .navigationTitle("Events")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { creating = true } label: { Image(systemName: "plus") }.accessibilityLabel("Create an event")
            }
        }
        .sheet(isPresented: $creating) { CreateEventView { e in items?.insert(e, at: 0) } }
        .task(id: type) { await load() }
    }

    private func load() async {
        do { items = try await model.api.events(type: type.isEmpty ? nil : type); error = nil }
        catch { if items == nil { self.error = errorText(error) } }
    }
}

struct EventRow: View {
    @Environment(AppModel.self) private var model
    let event: EventItem
    @State private var attending = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(event.title).font(.headline)
            Label(TimeText.dateTime(event.startDate), systemImage: "calendar").font(.subheadline)
            Label(event.isVirtual ? "Online" : event.location, systemImage: event.isVirtual ? "video" : "mappin").font(.subheadline)
            HStack {
                Chip(text: Labels.label(Labels.eventTypes, event.eventType))
                if !event.organizerName.isEmpty { Text("by \(event.organizerName)").font(.caption).foregroundStyle(Color.subtle) }
            }
            if !event.description.isEmpty { Text(RichText.plain(event.description)).font(.callout).lineLimit(4) }
            if !event.accessibilityFeatures.isEmpty {
                Text("Access: " + event.accessibilityFeatures.map { $0.replacingOccurrences(of: "_", with: " ") }.joined(separator: ", "))
                    .font(.footnote).foregroundStyle(Color.subtle)
            }
            HStack {
                Button(attending ? "You're going" : "Attend") {
                    Task {
                        do { try await model.api.attendEvent(event.id); attending = true; model.show("You're going to \(event.title)") }
                        catch { model.show(errorText(error)) }
                    }
                }
                .buttonStyle(.bordered)
                .disabled(attending)
                Text("\(event.attendeesCount + (attending ? 1 : 0)) going").font(.caption).foregroundStyle(Color.subtle)
                Spacer()
                if event.isVirtual, let link = event.virtualLink, let url = URL(string: link), url.scheme == "https" {
                    Link("Join link", destination: url)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

struct CreateEventView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let onCreated: (EventItem) -> Void
    @State private var title = ""
    @State private var description = ""
    @State private var type = "workshop"
    @State private var start = Date().addingTimeInterval(86400)
    @State private var isVirtual = false
    @State private var location = ""
    @State private var link = ""
    @State private var features: Set<String> = []
    @State private var busy = false
    @State private var error: String?

    private let featureChoices = [Choice("wheelchair_accessible", "Wheelchair accessible"), Choice("sign_language", "Sign language"),
                                  Choice("captions", "Captions"), Choice("audio_description", "Audio description"),
                                  Choice("quiet_space", "Quiet space"), Choice("large_print", "Large print")]

    var body: some View {
        NavigationStack {
            Form {
                TextField("Title", text: $title, prompt: Prompt.text("Title"))
                Picker("Type", selection: $type) { ForEach(Labels.eventTypes) { Text($0.label).tag($0.key) } }
                DatePicker("Starts", selection: $start, in: Date()...)
                Toggle("Online event", isOn: $isVirtual)
                if isVirtual { TextField("Meeting link (https://…)", text: $link, prompt: Prompt.text("Meeting link (https://…)")).keyboardType(.URL).textInputAutocapitalization(.never) }
                else { TextField("Location", text: $location, prompt: Prompt.text("Location")) }
                Section("Description") { TextField("What is it about?", text: $description, prompt: Prompt.text("What is it about?"), axis: .vertical).lineLimit(3...10) }
                Section("Accessibility") {
                    ForEach(featureChoices) { f in
                        Toggle(f.label, isOn: Binding(get: { features.contains(f.key) },
                                                      set: { if $0 { features.insert(f.key) } else { features.remove(f.key) } }))
                    }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("New event")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "Saving…" : "Create") { Task { await create() } }
                        .disabled(busy || title.trimmingCharacters(in: .whitespaces).isEmpty || (!isVirtual && location.isEmpty) || (isVirtual && link.isEmpty))
                }
            }
        }
    }

    private func create() async {
        busy = true; error = nil
        do {
            let e = try await model.api.createEvent(EventCreateRequest(
                title: title.trimmingCharacters(in: .whitespaces), description: description, eventType: type,
                location: isVirtual ? "Online" : location, isVirtual: isVirtual, virtualLink: isVirtual ? link : nil,
                startDate: ISO8601DateFormatter().string(from: start),
                accessibilityFeatures: featureChoices.map(\.key).filter { features.contains($0) }))
            onCreated(e); model.show("Event created"); dismiss()
        } catch { self.error = errorText(error) }
        busy = false
    }
}

// MARK: - Resources

struct ResourcesView: View {
    @Environment(AppModel.self) private var model
    @State private var category = ""
    @State private var query = ""
    @State private var items: [ResourceItem]?
    @State private var error: String?
    @State private var creating = false

    var body: some View {
        Loadable(value: items, error: error, retry: load) { list in
            List {
                Picker("Category", selection: $category) {
                    Text("All categories").tag("")
                    ForEach(Labels.resourceCategories) { Text($0.label).tag($0.key) }
                }
                if list.isEmpty { Text("No resources found.").foregroundStyle(Color.subtle) }
                ForEach(list) { r in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(r.title).font(.headline)
                        Chip(text: Labels.label(Labels.resourceCategories, r.category))
                        if !r.description.isEmpty { Text(RichText.plain(r.description)).font(.callout) }
                        if let c = r.content, !c.isEmpty { Text(RichText.plain(c)).font(.callout).foregroundStyle(Color.subtle).lineLimit(6) }
                        if let u = r.url, let url = URL(string: u), url.scheme == "https" {
                            Link(destination: url) { Label("Open resource", systemImage: "arrow.up.right.square") }
                                .accessibilityLabel("Open \(r.title)")
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .refreshable { await load() }
        }
        .navigationTitle("Resources")
        .searchable(text: $query, prompt: "Search resources")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { creating = true } label: { Image(systemName: "plus") }.accessibilityLabel("Share a resource")
            }
        }
        .sheet(isPresented: $creating) { CreateResourceView { r in items?.insert(r, at: 0) } }
        .task(id: "\(category)|\(query)") {
            if !query.isEmpty { try? await Task.sleep(for: .milliseconds(350)) }
            guard !Task.isCancelled else { return }
            await load()
        }
    }

    private func load() async {
        do {
            items = try await model.api.resources(category: category.isEmpty ? nil : category, search: query.isEmpty ? nil : query)
            error = nil
        } catch { if items == nil { self.error = errorText(error) } }
    }
}

struct CreateResourceView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let onCreated: (ResourceItem) -> Void
    @State private var title = ""
    @State private var description = ""
    @State private var category = "guide"
    @State private var url = ""
    @State private var tags = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                TextField("Title", text: $title, prompt: Prompt.text("Title"))
                Picker("Category", selection: $category) { ForEach(Labels.resourceCategories) { Text($0.label).tag($0.key) } }
                Section("Description") { TextField("What will people find?", text: $description, prompt: Prompt.text("What will people find?"), axis: .vertical).lineLimit(3...8) }
                TextField("Link (https://…, optional)", text: $url, prompt: Prompt.text("Link (https://…, optional)")).keyboardType(.URL).textInputAutocapitalization(.never)
                TextField("Tags, separated by commas", text: $tags, prompt: Prompt.text("Tags, separated by commas"))
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Share a resource")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "Saving…" : "Share") { Task { await create() } }
                        .disabled(busy || title.trimmingCharacters(in: .whitespaces).isEmpty || description.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func create() async {
        busy = true; error = nil
        do {
            let r = try await model.api.createResource(ResourceCreateRequest(
                title: title.trimmingCharacters(in: .whitespaces), description: description, category: category,
                url: url.isEmpty ? nil : url, content: nil,
                tags: tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }))
            onCreated(r); model.show("Resource shared"); dismiss()
        } catch { self.error = errorText(error) }
        busy = false
    }
}

// MARK: - Directory

struct DirectoryView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var focus = ""
    @State private var items: [Provider]?
    @State private var error: String?

    var body: some View {
        Loadable(value: items, error: error, retry: load) { list in
            List {
                Picker("Focus", selection: $focus) {
                    Text("All").tag("")
                    ForEach(Labels.disabilityCategories.filter { $0.key != "prefer_not_to_say" }) { Text($0.label).tag($0.key) }
                }
                if list.isEmpty { Text("No providers found.").foregroundStyle(Color.subtle) }
                ForEach(list) { p in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 4) {
                            Text(p.name).font(.headline)
                            if p.isVerified { Image(systemName: "checkmark.seal.fill").foregroundStyle(.blue).accessibilityLabel("Verified") }
                        }
                        if !p.location.isEmpty { Label(p.location, systemImage: "mappin").font(.subheadline) }
                        if !p.description.isEmpty { Text(p.description).font(.callout).lineLimit(4) }
                        if !p.services.isEmpty { Text(p.services.joined(separator: " · ")).font(.footnote).foregroundStyle(Color.subtle) }
                        if p.reviewsCount > 0 {
                            Text(String(format: "%.1f out of 5 (%ld reviews)", p.rating, p.reviewsCount)).font(.footnote)
                        }
                        HStack(spacing: 16) {
                            if let phone = p.phone, let url = URL(string: "tel:" + phone.filter { "+0123456789".contains($0) }) {
                                Link(destination: url) { Label("Call", systemImage: "phone") }.accessibilityLabel("Call \(p.name)")
                            }
                            if let email = p.email, let url = URL(string: "mailto:" + email) {
                                Link(destination: url) { Label("Email", systemImage: "envelope") }.accessibilityLabel("Email \(p.name)")
                            }
                            if let w = p.website, let url = URL(string: w), url.scheme == "https" || url.scheme == "http" {
                                Link(destination: url) { Label("Website", systemImage: "safari") }.accessibilityLabel("Website of \(p.name)")
                            }
                        }
                        .font(.subheadline)
                    }
                    .padding(.vertical, 4)
                }
            }
            .refreshable { await load() }
        }
        .navigationTitle("Directory")
        .searchable(text: $query, prompt: "Search providers")
        .task(id: "\(focus)|\(query)") {
            if !query.isEmpty { try? await Task.sleep(for: .milliseconds(350)) }
            guard !Task.isCancelled else { return }
            await load()
        }
    }

    private func load() async {
        do {
            items = try await model.api.providers(focus: focus.isEmpty ? nil : focus, search: query.isEmpty ? nil : query)
            error = nil
        } catch { if items == nil { self.error = errorText(error) } }
    }
}
