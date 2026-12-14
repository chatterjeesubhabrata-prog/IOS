import SwiftUI

/// One post in a feed or at the top of a post's page.
struct PostCard: View {
    @Environment(AppModel.self) private var model
    let post: Post
    var openable = true
    let onChange: (Post) -> Void
    var onDelete: (() -> Void)? = nil

    @State private var report: ReportTarget?
    @State private var confirmDelete = false
    @State private var confirmRepost = false

    private var isMine: Bool { post.authorId == model.me?.id }
    private var text: String { RichText.plain(post.content) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if !text.isEmpty {
                let parts = PostLinks.split(RichText.attributed(text, mentions: RichText.mentions(post.content)))
                Text(parts.0)
                    .font(.body)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                PostLinks(items: parts.1)
            }
            ForEach(RichText.images(post.content).prefix(4), id: \.self) { url in
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFit() }
                    else { Color.secondary.opacity(0.1).frame(height: 160) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .accessibilityLabel("Picture in the post")
            }
            if post.isRepost, let original = post.originalPost, !original.isNull { originalBox(original) }
            summary
            Divider()
            actions
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Open post") { if openable { model.push(.post(post.id)) } }
        .reportSheet($report)
        .confirmationDialog("Delete this post?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete post", role: .destructive) { Task { await delete() } }
        } message: { Text("This can't be undone.") }
        .confirmationDialog("Repost to your network?", isPresented: $confirmRepost, titleVisibility: .visible) {
            Button("Repost") { Task { await repost() } }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            Button { model.push(.profile(post.authorId)) } label: {
                HStack(spacing: 10) {
                    AvatarView(name: post.authorName, url: post.authorAvatar)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(post.authorName.isEmpty ? "Member" : post.authorName).font(.headline)
                        HStack(spacing: 4) {
                            Text(TimeText.ago(post.createdAt))
                            if post.visibility == "connections" { Image(systemName: "person.2.fill"); Text("Connections") }
                        }
                        .font(.caption).foregroundStyle(Color.subtle)
                    }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(post.authorName), \(TimeText.agoLong(post.createdAt))\(post.visibility == "connections" ? ", shared with connections" : "")")
            .accessibilityHint("Opens their profile")
            Spacer()
            Menu {
                if openable { Button { model.push(.post(post.id)) } label: { Label("Open post", systemImage: "arrow.up.right") } }
                Button { Task { await toggleBookmark() } } label: {
                    Label(post.isBookmarked ? "Remove from saved" : "Save post", systemImage: post.isBookmarked ? "bookmark.slash" : "bookmark")
                }
                ShareLink(item: AppConfig.web("/feeds?post=\(post.id)")) { Label("Share link", systemImage: "square.and.arrow.up") }
                if isMine {
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Delete post", systemImage: "trash") }
                } else {
                    Button(role: .destructive) {
                        report = ReportTarget(kind: "post", id: post.id, ownerId: post.authorId, ownerName: post.authorName, excerpt: post.content)
                    } label: { Label("Report post", systemImage: "flag") }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .frame(minWidth: 48, minHeight: 48)
                    .contentShape(Rectangle())
            }
            .frame(minWidth: 48, minHeight: 48)
            .accessibilityLabel("More options for this post")
        }
    }

    private func originalBox(_ o: JSONValue) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(o["author_name"]?.string ?? "Original post").font(.subheadline.weight(.semibold))
            Text(RichText.plain(o["content"]?.string)).font(.callout)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.4)))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Reposted from \(o["author_name"]?.string ?? "a member"): \(RichText.plain(o["content"]?.string))")
    }

    @ViewBuilder private var summary: some View {
        if post.totalReactions > 0 || post.commentsCount > 0 {
            HStack {
                if post.totalReactions > 0 {
                    let top = post.reactions.sorted { $0.value > $1.value }.prefix(3).map { Labels.reactionEmoji($0.key) }.joined()
                    HStack(spacing: 4) {
                        // Emoji are decoration (colour pictures, not text); VoiceOver reads the count.
                        Text(top).accessibilityHidden(true)
                        Text("\(post.totalReactions)")
                            .accessibilityLabel("\(post.totalReactions) reaction\(post.totalReactions == 1 ? "" : "s")")
                    }
                }
                Spacer()
                if post.commentsCount > 0 {
                    Text("\(post.commentsCount) comment\(post.commentsCount == 1 ? "" : "s")")
                }
            }
            .font(.footnote).foregroundStyle(Color.subtle)
        }
    }

    private var actions: some View {
        HStack {
            Menu {
                ForEach(Labels.reactions) { r in
                    Button("\(r.emoji) \(r.label)") { react(r.key) }
                }
            } label: {
                Label(post.userReaction == nil ? "Like" : Labels.reactionLabel(post.userReaction),
                      systemImage: post.userReaction == nil ? "hand.thumbsup" : "hand.thumbsup.fill")
                    .frame(minHeight: 44)
            } primaryAction: {
                react(post.userReaction ?? "like")
            }
            .accessibilityLabel(post.userReaction == nil ? "Like" : "Reacted \(Labels.reactionLabel(post.userReaction))")
            .accessibilityHint("Double-tap to like or remove. Touch and hold for more reactions.")
            Spacer()
            Button { if openable { model.push(.post(post.id)) } } label: {
                Label("Comment", systemImage: "bubble.left").frame(minHeight: 44)
            }
            Spacer()
            Button { confirmRepost = true } label: {
                Label("Repost", systemImage: "arrow.2.squarepath").frame(minHeight: 44)
            }
        }
        .labelStyle(.titleAndIcon)
        .font(.subheadline)
        .buttonStyle(.borderless)
    }

    private func react(_ type: String) {
        let before = post
        onChange(post.withReaction(type))
        Task {
            do { try await model.api.react(post.id, type: type) }
            catch { onChange(before); model.show(errorText(error)) }
        }
    }

    private func toggleBookmark() async {
        do {
            var p = post
            p.isBookmarked = try await model.api.bookmark(post.id)
            onChange(p)
            model.show(p.isBookmarked ? "Saved" : "Removed from saved")
        } catch { model.show(errorText(error)) }
    }

    private func repost() async {
        do { _ = try await model.api.repost(post.id, commentary: nil); model.show("Reposted") }
        catch { model.show(errorText(error)) }
    }

    private func delete() async {
        do { try await model.api.deletePost(post.id); onDelete?(); model.show("Post deleted") }
        catch { model.show(errorText(error)) }
    }
}
