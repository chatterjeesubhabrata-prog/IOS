import SwiftUI

/// Something a member can report to the moderators.
struct ReportTarget: Identifiable, Hashable {
    var kind: String          // post, comment, member, message, forum, group
    var id: String
    var ownerId: String? = nil
    var ownerName: String? = nil
    var excerpt: String? = nil
}

/// Report form. The backend has no report API, so reports go to the moderators through
/// POST /contact as a structured email (same as the Android app).
struct ReportSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let target: ReportTarget
    @State private var reason = "harassment"
    @State private var details = ""
    @State private var alsoBlock = false
    @State private var sending = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Reason", selection: $reason) {
                        ForEach(Labels.reportReasons) { Text($0.label).tag($0.key) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: { SectionTitle("What's wrong?") }
                Section("Details (optional)") {
                    TextField("Tell us more", text: $details, prompt: Prompt.text("Tell us more"), axis: .vertical)
                        .lineLimit(2...6)
                        .onChange(of: details) { _, v in if v.count > 1000 { details = String(v.prefix(1000)) } }
                }
                if let owner = target.ownerId, owner != model.me?.id {
                    Toggle("Also block \(target.ownerName ?? "this member")", isOn: $alsoBlock)
                }
                if let error {
                    Text(error).foregroundStyle(.red).accessibilityAddTraits(.isStaticText)
                }
                Section {
                    Text("Moderators review reports within 24 hours. For urgent safety concerns contact local emergency services.")
                        .font(.footnote).foregroundStyle(Color.subtle)
                }
            }
            .navigationTitle("Report \(target.kind)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(sending ? "Sending…" : "Send") { Task { await send() } }.disabled(sending)
                }
            }
        }
    }

    private func send() async {
        guard let me = model.me else { return }
        sending = true; error = nil
        let label = Labels.label(Labels.reportReasons, reason)
        var body = "IN-APP REPORT (MyEnAb iOS \(AppConfig.version))\n"
        body += "Type: \(target.kind)\nItem id: \(target.id)\n"
        if let o = target.ownerId { body += "Reported member: \(target.ownerName ?? "") (id \(o))\n" }
        body += "Reason: \(label)\n"
        let d = details.trimmingCharacters(in: .whitespacesAndNewlines)
        if !d.isEmpty { body += "Details: \(d)\n" }
        let ex = String(RichText.plain(target.excerpt).prefix(500))
        if !ex.isEmpty { body += "Content: \"\(ex)\"\n" }
        body += "Reporter: \(me.name) (id \(me.id))\n"
        do {
            try await model.api.contact(ContactRequest(
                name: String((me.name.isEmpty ? "MyEnAb member" : me.name).prefix(100)),
                email: me.email ?? "",
                subject: String("[Report] \(target.kind) \(target.id) – \(label)".prefix(200)),
                message: String(body.prefix(5000))))
            if alsoBlock, let o = target.ownerId { try? await model.api.block(o) }
            model.show(alsoBlock ? "Thanks. Report sent and \(target.ownerName ?? "the member") is blocked." : "Thanks. Your report was sent to our moderators.")
            dismiss()
        } catch {
            self.error = errorText(error) + " You can also email \(AppConfig.supportEmail)."
        }
        sending = false
    }
}

extension View {
    func reportSheet(_ target: Binding<ReportTarget?>) -> some View {
        sheet(item: target) { ReportSheet(target: $0) }
    }
}

struct BlockedUsersView: View {
    @Environment(AppModel.self) private var model
    @State private var blocked: [User]?
    @State private var muted: [User] = []
    @State private var error: String?

    var body: some View {
        Loadable(value: blocked, error: error, retry: load) { blocked in
            List {
                Section {
                    if blocked.isEmpty { Text("You haven't blocked anyone.").foregroundStyle(Color.subtle) }
                    ForEach(blocked) { u in
                        HStack {
                            AvatarView(name: u.displayName, url: u.avatarUrl, size: 36)
                            Text(u.displayName)
                            Spacer()
                            Button("Unblock") { Task { try? await model.api.unblock(u.id); await load() } }
                                .buttonStyle(.bordered)
                                .accessibilityLabel("Unblock \(u.displayName)")
                        }
                    }
                } header: { SectionTitle("Blocked") } footer: {
                    FootnoteText("Blocked members can't see your profile or posts, message you or send requests.")
                }
                Section {
                    if muted.isEmpty { Text("You haven't muted anyone.").foregroundStyle(Color.subtle) }
                    ForEach(muted) { u in
                        HStack {
                            AvatarView(name: u.displayName, url: u.avatarUrl, size: 36)
                            Text(u.displayName)
                            Spacer()
                            Button("Unmute") { Task { try? await model.api.unmute(u.id); await load() } }
                                .buttonStyle(.bordered)
                                .accessibilityLabel("Unmute \(u.displayName)")
                        }
                    }
                } header: { SectionTitle("Muted") } footer: {
                    FootnoteText("You won't see posts from muted members. They aren't told.")
                }
            }
        }
        .navigationTitle("Blocked and muted")
        .task { await load() }
    }

    private func names(_ ids: [String]) async -> [User] {
        var out: [User] = []
        for id in ids {
            out.append((try? await model.api.user(id)) ?? User(id: id, name: "Member"))
        }
        return out
    }

    private func load() async {
        do {
            let b = try await model.api.blocks().map(\.targetId)
            let m = (try? await model.api.mutes())?.map(\.targetId) ?? []
            blocked = await names(b)
            muted = await names(m)
            error = nil
        } catch { self.error = errorText(error) }
    }
}

struct GuidelinesView: View {
    var body: some View {
        List {
            Section {
                Text("MyEnAb is a safe, inclusive community for people with disabilities, their families and supporters. These rules apply to posts, comments, forums, messages and profiles.")
            }
            ForEach(Labels.communityRules) { rule in
                Section {
                    Text(rule.label)
                } header: {
                    SectionTitle(rule.key).font(.headline).accessibilityAddTraits(.isHeader)
                }
            }
            Section {
                Text("Use the ⋯ menu on a post, the Report button on a comment, the ⋯ menu on a profile or chat, or touch and hold a message. You can also block or mute anyone from their profile. Moderators review reports within 24 hours and may remove content or suspend accounts. For urgent safety concerns contact local emergency services.")
            } header: { SectionTitle("How to report").font(.headline).accessibilityAddTraits(.isHeader) }
            Section {
                WebLinkRow(title: "Terms of Service", path: "/terms")
                WebLinkRow(title: "Privacy Policy", path: "/privacy")
            }
        }
        .navigationTitle("Community guidelines")
    }
}

/// Permanent account deletion (App Store guideline 5.1.1(v)): DELETE /privacy/delete-account.
struct DeleteAccountView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var confirm = ""
    @State private var busy = false
    @State private var error: String?

    private var needsPassword: Bool { (model.me?.authProvider ?? "email") != "google" }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("This permanently deletes your MyEnAb profile, messages, connections and notifications. It can't be undone.")
                    Text("Posts, comments and forum discussions you shared are not removed automatically: delete your posts first, or email \(AppConfig.supportEmail) to have the rest removed.")
                        .foregroundStyle(Color.subtle)
                }
                if needsPassword {
                    Section("Your password") {
                        SecureField("Password", text: $password, prompt: Prompt.text("Password"))
                            .textContentType(.password)
                    }
                }
                Section {
                    TextField("Type DELETE to confirm", text: $confirm, prompt: Prompt.text("Type DELETE to confirm"))
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                } footer: { FootnoteText("Type DELETE in capital letters.") }
                if let error { Text(error).foregroundStyle(.red) }
                Section {
                    Button(role: .destructive) { Task { await delete() } } label: {
                        Text(busy ? "Deleting…" : "Delete my account permanently")
                    }
                    .disabled(busy || confirm != "DELETE" || (needsPassword && password.isEmpty))
                }
            }
            .navigationTitle("Delete account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    private func delete() async {
        guard let me = model.me else { return }
        busy = true; error = nil
        do {
            if needsPassword {
                // Re-check the password before deleting (the session token alone isn't enough).
                _ = try await model.api.login(email: me.email ?? "", password: password)
            }
            try await model.api.deleteAccount()
            dismiss()
            await model.logout(message: "Your account was deleted.")
        } catch let e as APIError where e.status == 401 {
            error = "That password isn't right."
        } catch {
            self.error = errorText(error)
        }
        busy = false
    }
}
