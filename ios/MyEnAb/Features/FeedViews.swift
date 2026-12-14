import SwiftUI

struct FeedView: View {
    @Environment(AppModel.self) private var model
    var hashtag: String? = nil
    @State private var posts: [Post] = []
    @State private var loaded = false
    @State private var error: String?
    @State private var loadingMore = false
    @State private var endReached = false
    @State private var composing = false

    var body: some View {
        Group {
            if !loaded && error == nil {
                ProgressView("Loading posts…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !loaded, let error {
                ErrorStateView(message: error) { await load(reset: true) }
            } else {
                List {
                    if posts.isEmpty {
                        ContentUnavailableView("No posts yet", systemImage: "text.bubble",
                                               description: Text(hashtag == nil ? "Posts from the community and your connections appear here." : "No posts with this hashtag yet."))
                            .listRowSeparator(.hidden)
                    }
                    ForEach(posts) { p in
                        PostCard(post: p, onChange: { replace($0) }, onDelete: { posts.removeAll { $0.id == p.id } })
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                            .listRowBackground(Color.clear)
                            .onAppear { if p.id == posts.last?.id { Task { await loadMore() } } }
                    }
                    if loadingMore { ProgressView().frame(maxWidth: .infinity).listRowSeparator(.hidden) }
                }
                .listStyle(.plain)
                .background(Color(.systemGroupedBackground))
                .refreshable { await load(reset: true) }
            }
        }
        .navigationTitle(hashtag.map { "#\($0)" } ?? "Home")
        .toolbar {
            if hashtag == nil {
                ToolbarItem(placement: .topBarLeading) {
                    Button { model.push(.search) } label: { Image(systemName: "magnifyingglass") }
                        .accessibilityLabel("Find people")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { composing = true } label: { Image(systemName: "square.and.pencil") }
                        .accessibilityLabel("New post")
                }
            }
        }
        .sheet(isPresented: $composing) {
            CreatePostView { post in posts.insert(post, at: 0) }
        }
        .task { if !loaded { await load(reset: true) } }
    }

    private func replace(_ p: Post) {
        if let i = posts.firstIndex(where: { $0.id == p.id }) { posts[i] = p }
    }

    private func load(reset: Bool) async {
        do {
            let page = try await model.api.feed(limit: 20, skip: 0, hashtag: hashtag)
            posts = page
            endReached = page.count < 20
            loaded = true
            error = nil
        } catch {
            if loaded { model.show(errorText(error)) } else { self.error = errorText(error) }
        }
    }

    private func loadMore() async {
        guard !loadingMore, !endReached, loaded else { return }
        loadingMore = true
        defer { loadingMore = false }
        do {
            let page = try await model.api.feed(limit: 20, skip: posts.count, hashtag: hashtag)
            let known = Set(posts.map(\.id))
            posts += page.filter { !known.contains($0.id) }
            endReached = page.count < 20
        } catch { model.show(errorText(error)) }
    }
}

struct BookmarksView: View {
    @Environment(AppModel.self) private var model
    @State private var posts: [Post]?
    @State private var error: String?

    var body: some View {
        Loadable(value: posts, error: error, retry: load) { list in
            List {
                if list.isEmpty {
                    ContentUnavailableView("No saved posts", systemImage: "bookmark", description: Text("Use Save post in a post's ⋯ menu."))
                }
                ForEach(list) { p in
                    PostCard(post: p, onChange: { new in
                        if new.isBookmarked { posts = posts?.map { $0.id == new.id ? new : $0 } }
                        else { posts?.removeAll { $0.id == new.id } }
                    })
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .refreshable { await load() }
        }
        .navigationTitle("Saved posts")
        .task { await load() }
    }

    private func load() async {
        do { posts = try await model.api.bookmarks(); error = nil } catch { self.error = errorText(error) }
    }
}

struct PostDetailView: View {
    @Environment(AppModel.self) private var model
    let postId: String
    @State private var post: Post?
    @State private var comments: [Comment] = []
    @State private var error: String?
    @State private var draft = ""
    @State private var replyTo: Comment?
    @State private var sending = false
    @State private var report: ReportTarget?
    @FocusState private var composerFocused: Bool

    var body: some View {
        Loadable(value: post, error: error, retry: load) { p in
            List {
                PostCard(post: p, openable: false, onChange: { post = $0 }, onDelete: { _ = model.paths[model.selectedTab]?.popLast() })
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                Section {
                    if comments.isEmpty {
                        Text("No comments yet. Be the first.").foregroundStyle(Color.subtle)
                    }
                    ForEach(comments) { c in
                        CommentRow(comment: c, depth: 0, onReply: { replyTo = $0; composerFocused = true }, onReport: { report = $0 })
                    }
                } header: {
                    SectionTitle("Comments").accessibilityAddTraits(.isHeader)
                }
            }
            .listStyle(.insetGrouped)
            .refreshable { await load() }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    if let r = replyTo {
                        HStack {
                            Text("Replying to \(r.authorName)").font(.footnote)
                            Spacer()
                            Button("Cancel reply") { replyTo = nil }.font(.footnote)
                        }
                        .padding(.horizontal).padding(.top, 6)
                        .background(.bar)
                    }
                    Composer(placeholder: replyTo == nil ? "Write a comment" : "Write a reply", text: $draft, sending: sending) {
                        Task { await send() }
                    }
                    .focused($composerFocused)
                }
            }
        }
        .navigationTitle("Post")
        .navigationBarTitleDisplayMode(.inline)
        .reportSheet($report)
        .task { if post == nil { await load() } }
    }

    private func load() async {
        do {
            async let p = model.api.post(postId)
            async let c = model.api.comments(postId)
            post = try await p
            comments = (try? await c) ?? []
            error = nil
        } catch { self.error = errorText(error) }
    }

    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        sending = true
        defer { sending = false }
        do {
            _ = try await model.api.addComment(postId, CommentRequest(content: text, parentId: replyTo?.id))
            draft = ""
            replyTo = nil
            comments = (try? await model.api.comments(postId)) ?? comments
            post?.commentsCount += 1
            UIAccessibility.post(notification: .announcement, argument: "Comment posted")
        } catch { model.show(errorText(error)) }
    }
}

struct CommentRow: View {
    @Environment(AppModel.self) private var model
    let comment: Comment
    let depth: Int
    let onReply: (Comment) -> Void
    let onReport: (ReportTarget) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                AvatarView(name: comment.authorName, url: comment.authorAvatar, size: 32)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Button(comment.authorName.isEmpty ? "Member" : comment.authorName) { model.push(.profile(comment.authorId)) }
                            .font(.subheadline.weight(.semibold))
                            .buttonStyle(.plain)
                        Text(TimeText.ago(comment.createdAt))
                            .font(.caption).foregroundStyle(Color.subtle)
                            .accessibilityLabel(TimeText.agoLong(comment.createdAt))
                        if comment.isPinned { Image(systemName: "pin.fill").font(.caption).accessibilityLabel("Pinned") }
                    }
                    Text(RichText.attributed(RichText.plain(comment.content), mentions: RichText.mentions(comment.content)))
                        .font(.callout)
                    HStack(spacing: 16) {
                        if depth < 2 {
                            Button("Reply") { onReply(comment) }
                                .accessibilityLabel("Reply to \(comment.authorName)")
                        }
                        if comment.authorId != model.me?.id {
                            Button("Report") {
                                onReport(ReportTarget(kind: "comment", id: comment.id, ownerId: comment.authorId, ownerName: comment.authorName, excerpt: comment.content))
                            }
                            .accessibilityLabel("Report comment by \(comment.authorName)")
                        }
                    }
                    .font(.footnote)
                    .buttonStyle(.borderless)
                    .frame(minHeight: 32)
                }
            }
            ForEach(comment.replies) { r in
                CommentRow(comment: r, depth: depth + 1, onReply: onReply, onReport: onReport)
                    .padding(.leading, 24)
            }
        }
        .padding(.vertical, 4)
    }
}

struct CreatePostView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let onPosted: (Post) -> Void
    @State private var text = ""
    @State private var visibility = "public"
    @State private var posting = false
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What would you like to share?", text: $text, prompt: Prompt.text("What would you like to share?"), axis: .vertical)
                        .lineLimit(6...16)
                        .focused($focused)
                } footer: {
                    FootnoteText("Add #hashtags so others can find your post.")
                }
                Section("Who can see it") {
                    Picker("Who can see it", selection: $visibility) {
                        Text("Everyone").tag("public")
                        Text("Connections only").tag("connections")
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("New post")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(posting ? "Posting…" : "Post") { Task { await post() } }
                        .disabled(posting || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear { focused = true }
        }
    }

    private func post() async {
        posting = true; error = nil
        do {
            let p = try await model.api.createPost(CreatePostRequest(content: RichText.toHTML(text), visibility: visibility, hashtags: RichText.hashtags(in: text)))
            onPosted(p)
            model.show("Posted")
            dismiss()
        } catch { self.error = errorText(error) }
        posting = false
    }
}
