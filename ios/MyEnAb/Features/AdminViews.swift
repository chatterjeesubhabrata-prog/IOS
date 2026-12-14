import SwiftUI
import Charts

/*
 * Administrator dashboard: the same four areas as www.myenab.com/admin, using the same
 * /api/seo-admin endpoints. Only the administrator account sees the menu entry or the route
 * (User.isAdmin from /auth/me), and this screen re-checks /seo-admin/access; the server answers
 * 404 to everyone else, so the data stays protected even if the app were modified.
 */
struct AdminView: View {
    @Environment(AppModel.self) private var model
    enum Area: String, CaseIterable { case overview = "Users & visits", moderation = "Publishing approval", seo = "SEO pages", links = "Link health" }
    @State private var allowed: Bool?
    @State private var checkError: String?
    @State private var area: Area = .overview

    var body: some View {
        Group {
            if let checkError {
                ErrorStateView(message: checkError) { await check() }
            } else if allowed == nil {
                ProgressView("Checking access…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if allowed == false {
                NotAllowedView()
            } else {
                VStack(spacing: 0) {
                    Picker("Area", selection: $area) {
                        ForEach(Area.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .padding(.horizontal)
                    switch area {
                    case .overview: AdminOverview()
                    case .moderation: AdminModeration()
                    case .seo: AdminSeoPages()
                    case .links: AdminLinkHealth()
                    }
                }
            }
        }
        .navigationTitle("Admin dashboard")
        .navigationBarTitleDisplayMode(.inline)
        .task { if allowed == nil { await check() } }
    }

    private func check() async {
        checkError = nil
        do { try await model.api.adminAccess(); allowed = true }
        catch let e as APIError where [401, 403, 404].contains(e.status ?? 0) { allowed = false }
        catch { checkError = errorText(error) }
    }
}

private func fmt(_ n: Int) -> String { NumberFormat.grouped(n) }

private struct StatTile: View {
    let label: String
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(Color.subtle)
            Text(value).font(.title2.bold())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

// MARK: Users & visits

struct AdminOverview: View {
    @Environment(AppModel.self) private var model
    @State private var data: JSONValue?
    @State private var error: String?
    @State private var days = 30
    @State private var showTable = false

    var body: some View {
        Loadable(value: data, error: error, retry: load) { d in
            let users = d["users"] ?? .null
            let visits = d["visits"] ?? .null
            let period = visits["period_days"]?.int ?? days
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Members").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))], spacing: 8) {
                        StatTile(label: "Total users", value: fmt(users["total"]?.int ?? 0))
                        StatTile(label: "Verified users", value: fmt(users["verified"]?.int ?? 0))
                        StatTile(label: "New in 7 days", value: fmt(users["new_7_days"]?.int ?? 0))
                        StatTile(label: "New in 30 days", value: fmt(users["new_30_days"]?.int ?? 0))
                    }
                    Text("Users by type").font(.headline)
                    let byType = users["by_type"]?.object ?? [:]
                    let typeKeys = byType.keys.sorted()
                    ForEach(typeKeys, id: \.self) { k in
                        LabeledContent(k.replacingOccurrences(of: "_", with: " ").capitalized, value: fmt(byType[k]?.int ?? 0))
                    }

                    Text("Visits").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    Picker("Period", selection: $days) {
                        Text("7 days").tag(7); Text("30 days").tag(30); Text("90 days").tag(90)
                    }
                    .pickerStyle(.segmented)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))], spacing: 8) {
                        StatTile(label: "Site visits (all time)", value: fmt(visits["site_visits_total"]?.int ?? 0))
                        StatTile(label: "Page views, last \(period) days", value: fmt(visits["page_views_period"]?.int ?? 0))
                    }
                    let series = (visits["page_views_by_day"]?.array ?? []).map { (day: $0["day"]?.string ?? "", count: $0["count"]?.int ?? 0) }
                    if !series.isEmpty {
                        Text("Page views per day (UTC)").font(.headline)
                        Chart(series.indices, id: \.self) { i in
                            BarMark(x: .value("Day", series[i].day), y: .value("Page views", series[i].count))
                        }
                        .chartXAxis(.hidden)
                        .frame(height: 180)
                        Button(showTable ? "Hide table" : "Show as table") { showTable.toggle() }
                        if showTable {
                            ForEach(series.indices, id: \.self) { i in LabeledContent(series[i].day, value: fmt(series[i].count)) }
                        }
                    }
                    Text("Most viewed pages, last \(period) days").font(.headline)
                    let top = visits["top_pages"]?.array ?? []
                    if top.isEmpty { Text("No page views recorded yet.").foregroundStyle(Color.subtle) }
                    ForEach(top.indices, id: \.self) { i in
                        LabeledContent {
                            Text(fmt(top[i]["count"]?.int ?? 0))
                        } label: {
                            Text(top[i]["path"]?.string ?? "").font(.footnote.monospaced())
                        }
                    }
                }
                .padding()
            }
            .refreshable { await load() }
        }
        .task(id: days) { await load() }
    }

    private func load() async {
        do { data = try await model.api.adminOverview(days: days); error = nil } catch { self.error = errorText(error) }
    }
}

// MARK: Publishing approval

struct AdminModeration: View {
    @Environment(AppModel.self) private var model
    @State private var status = "pending"
    @State private var items: [JSONValue]?
    @State private var error: String?
    @State private var reasons: [String: String] = [:]
    @State private var busy: String?
    @State private var confirmRemove: JSONValue?

    var body: some View {
        VStack(spacing: 0) {
            Picker("Show requests that are", selection: $status) {
                ForEach(["pending", "approved", "rejected", "withdrawn", "removed"], id: \.self) { Text($0.capitalized).tag($0) }
            }
            .pickerStyle(.menu)
            Loadable(value: items, error: error, retry: load) { list in
                List {
                    if list.isEmpty { Text("Nothing here.").foregroundStyle(Color.subtle) }
                    ForEach(list.indices, id: \.self) { i in item(list[i]) }
                }
                .refreshable { await load() }
            }
        }
        .task(id: status) { items = nil; await load() }
        .confirmationDialog("Remove permanently?", isPresented: Binding(get: { confirmRemove != nil }, set: { if !$0 { confirmRemove = nil } }), titleVisibility: .visible) {
            Button("Remove", role: .destructive) { if let it = confirmRemove { Task { await decide(it, "remove") } } }
        } message: {
            Text("“\(confirmRemove?["title"]?.string ?? "")” will be removed from the public site. This can't be undone.")
        }
    }

    @ViewBuilder private func item(_ it: JSONValue) -> some View {
        let id = it["id"]?.string ?? ""
        let a = it["assessment"] ?? .null
        let st = it["status"]?.string ?? ""
        VStack(alignment: .leading, spacing: 8) {
            Text("\(it["kind"]?.string ?? "") · \(it["category"]?.string ?? "") · by \(it["author_name"]?.string ?? "") · byline: \(it["attribution"]?.string ?? "")")
                .font(.caption).foregroundStyle(Color.subtle)
            Text(it["title"]?.string ?? "(untitled)").font(.headline).accessibilityAddTraits(.isHeader)
            Text([
                "spam \(a["spam_score"]?.string ?? "–")/100",
                "quality \(a["quality_score"]?.string ?? "–")/100",
                a["index_allowed"]?.bool == true ? "indexable" : "noindex by default",
                a["sensitive"]?.bool == true ? "⚠︎ sensitive – read carefully" : nil,
            ].compactMap { $0 }.joined(separator: " · "))
            .font(.footnote)
            .foregroundStyle(a["sensitive"]?.bool == true ? Color.red : Color.secondary)
            ForEach((a["reasons"]?.array ?? []).indices, id: \.self) { i in
                Text("• " + (a["reasons"]?.array[i].string ?? "")).font(.footnote)
            }
            DisclosureGroup("Read full text") { Text(it["body"]?.string ?? "").font(.callout) }
            if let r = it["decision_reason"]?.string, !r.isEmpty { Text("Last decision: \(r)").font(.footnote).foregroundStyle(Color.subtle) }
            if !["withdrawn", "removed"].contains(st) {
                TextField("Note to the author (required to decline or remove)", text: Binding(
                    get: { reasons[id] ?? "" }, set: { reasons[id] = String($0.prefix(500)) }), axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Button("Approve") { Task { await decide(it, "approve") } }.buttonStyle(.borderedProminent)
                    Button("Approve, noindex") { Task { await decide(it, "approve_noindex") } }.buttonStyle(.bordered)
                }
                .disabled(busy == id)
                HStack {
                    Button("Decline") { Task { await decide(it, "reject") } }.buttonStyle(.bordered)
                    Button("Remove permanently", role: .destructive) {
                        if (reasons[id] ?? "").trimmingCharacters(in: .whitespaces).isEmpty { model.show("Please give the author a reason") }
                        else { confirmRemove = it }
                    }
                    .buttonStyle(.bordered)
                }
                .disabled(busy == id)
            }
            if st == "approved", let path = it["path"]?.string {
                Link("View public page", destination: AppConfig.web(path))
            }
        }
        .buttonStyle(.borderless)
        .padding(.vertical, 6)
    }

    private func load() async {
        do { items = try await model.api.adminModeration(status: status).array; error = nil } catch { self.error = errorText(error) }
    }

    private func decide(_ it: JSONValue, _ decision: String) async {
        guard let id = it["id"]?.string, let kind = it["kind"]?.string else { return }
        let reason = (reasons[id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if (decision == "reject" || decision == "remove") && reason.isEmpty { model.show("Please give the author a reason"); return }
        busy = id
        defer { busy = nil }
        do {
            let r = try await model.api.adminModerate(kind: kind, id: id, decision: decision, reason: reason)
            model.show(decision.hasPrefix("approve") ? "Published (\(r["robots"]?.string ?? "ok"))" : "Saved")
            await load()
        } catch { model.show(errorText(error)) }
    }
}

// MARK: SEO pages

struct SeoForm: Equatable {
    var path = "", title = "", description = "", canonical = "", ogImage = ""
    var published = true, robotsIndex = true, robotsFollow = true, sitemapInclude = true
    var priority = "", changefreq = "", alternates = ""

    init() {}
    init(_ r: JSONValue) {
        path = r["path"]?.string ?? ""; title = r["title"]?.string ?? ""; description = r["description"]?.string ?? ""
        canonical = r["canonical"]?.string ?? ""; ogImage = r["og_image"]?.string ?? ""
        published = r["published"]?.boolValue ?? true; robotsIndex = r["robots_index"]?.boolValue ?? true
        robotsFollow = r["robots_follow"]?.boolValue ?? true; sitemapInclude = r["sitemap_include"]?.boolValue ?? true
        priority = r["sitemap_priority"]?.string ?? ""; changefreq = r["sitemap_changefreq"]?.string ?? ""
        alternates = (r["alternates"]?.object ?? [:]).sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value.string ?? "")" }.joined(separator: "\n")
    }

    func json() -> JSONValue {
        func opt(_ s: String) -> JSONValue { let t = s.trimmingCharacters(in: .whitespaces); return t.isEmpty ? .null : .string(t) }
        var alt: [String: JSONValue] = [:]
        for line in alternates.split(separator: "\n") where line.contains("=") {
            let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2 { alt[parts[0]] = .string(parts[1]) }
        }
        return .object([
            "path": .string(path.trimmingCharacters(in: .whitespaces)), "title": opt(title), "description": opt(description),
            "canonical": opt(canonical), "og_image": opt(ogImage),
            "published": .bool(published), "robots_index": .bool(robotsIndex), "robots_follow": .bool(robotsFollow),
            "sitemap_include": .bool(sitemapInclude),
            "sitemap_priority": Double(priority.trimmingCharacters(in: .whitespaces)).map { .number($0) } ?? .null,
            "sitemap_changefreq": opt(changefreq), "alternates": .object(alt),
        ])
    }
}

struct AdminSeoPages: View {
    @Environment(AppModel.self) private var model
    @State private var rows: [JSONValue]?
    @State private var loadError: String?
    @State private var form = SeoForm()
    @State private var errors: [String] = []
    @State private var saving = false
    @State private var confirmReset: String?

    var body: some View {
        Form {
            Section {
                if !errors.isEmpty {
                    VStack(alignment: .leading) { ForEach(errors, id: \.self) { Text("• \($0)").foregroundStyle(.red).font(.footnote) } }
                }
                TextField("Page path (required), e.g. /disability/autism", text: $form.path, prompt: Prompt.text("Page path (required), e.g. /disability/autism")).textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("Title (\(form.title.count)/70)", text: $form.title, prompt: Prompt.text("Title (\(form.title.count)/70)"))
                    .onChange(of: form.title) { _, v in if v.count > 70 { form.title = String(v.prefix(70)) } }
                TextField("Meta description (\(form.description.count)/200)", text: $form.description, prompt: Prompt.text("Meta description (\(form.description.count)/200)"), axis: .vertical).lineLimit(2...5)
                    .onChange(of: form.description) { _, v in if v.count > 200 { form.description = String(v.prefix(200)) } }
                Text(form.description.count > 160 ? "Over 160 characters: search engines may cut it short." : "Aim for 120–160 characters.")
                    .font(.footnote).foregroundStyle(Color.subtle)
                TextField("Canonical URL (/path or https://…)", text: $form.canonical, prompt: Prompt.text("Canonical URL (/path or https://…)")).textInputAutocapitalization(.never)
                TextField("Social sharing image (/og-default.png)", text: $form.ogImage, prompt: Prompt.text("Social sharing image (/og-default.png)")).textInputAutocapitalization(.never)
            } header: { SectionTitle("Page settings") } footer: {
                FootnoteText("Leave a field empty to keep the page's default. Members-only areas can't be changed here.")
            }
            Section("Visibility") {
                Toggle("Published (unpublished pages answer 404)", isOn: $form.published)
                Toggle("Allow search engines to index", isOn: $form.robotsIndex)
                Toggle("Allow search engines to follow links", isOn: $form.robotsFollow)
                Toggle("Include in sitemap", isOn: $form.sitemapInclude)
                TextField("Sitemap priority (0–1)", text: $form.priority, prompt: Prompt.text("Sitemap priority (0–1)")).keyboardType(.decimalPad)
                Picker("Change frequency", selection: $form.changefreq) {
                    Text("Default").tag("")
                    ForEach(["daily", "weekly", "monthly", "yearly"], id: \.self) { Text($0).tag($0) }
                }
            }
            Section {
                TextField("en=/page\nhi=/hi/page", text: $form.alternates, prompt: Prompt.text("en=/page\nhi=/hi/page"), axis: .vertical).lineLimit(2...6).font(.footnote.monospaced())
                    .textInputAutocapitalization(.never)
            } header: { SectionTitle("Language versions (hreflang)") } footer: { FootnoteText("One per line, only for translations that really exist.") }
            Section {
                Button(saving ? "Saving…" : "Save settings") { Task { await save() } }
                    .disabled(saving || form.path.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Clear") { form = SeoForm(); errors = [] }
            }
            Section("Customised pages") {
                if let loadError { Text(loadError).foregroundStyle(.red); Button("Try again") { Task { await load() } } }
                else if rows == nil { ProgressView() }
                else if rows?.isEmpty == true { Text("No pages customised. All pages use their built-in titles and descriptions.").foregroundStyle(Color.subtle) }
                ForEach((rows ?? []).indices, id: \.self) { i in
                    let r = rows![i]
                    let path = r["path"]?.string ?? ""
                    VStack(alignment: .leading, spacing: 4) {
                        Text(path).font(.footnote.monospaced())
                        Text(r["title"]?.string ?? "default title")
                        Text([r["published"]?.bool == true ? "published" : "unpublished",
                              r["robots_index"]?.bool == true ? "index" : "noindex",
                              r["sitemap_include"]?.bool == true ? "in sitemap" : "not in sitemap"].joined(separator: " · "))
                            .font(.caption).foregroundStyle(Color.subtle)
                        HStack(spacing: 20) {
                            Button("Edit") { form = SeoForm(r); errors = [] }.accessibilityLabel("Edit \(path)")
                            Button("Reset", role: .destructive) { confirmReset = path }.accessibilityLabel("Reset \(path)")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
        .task { await load() }
        .confirmationDialog("Reset page settings?", isPresented: Binding(get: { confirmReset != nil }, set: { if !$0 { confirmReset = nil } }), titleVisibility: .visible) {
            Button("Reset", role: .destructive) {
                if let p = confirmReset {
                    Task {
                        do { try await model.api.adminDeleteSeoPage(path: p); await load() }
                        catch { model.show("Could not remove: " + errorText(error)) }
                    }
                }
            }
        } message: { Text("Remove the custom settings for \(confirmReset ?? "")? The page goes back to its defaults.") }
    }

    private func load() async {
        do { rows = try await model.api.adminSeoPages().array; loadError = nil } catch { loadError = errorText(error) }
    }

    private func save() async {
        saving = true; errors = []
        do {
            try await model.api.adminSaveSeoPage(form.json())
            model.show("Saved. The public site picks it up within a minute.")
            form = SeoForm()
            await load()
        } catch let e as APIError { errors = e.allMessages }
        catch { errors = [errorText(error)] }
        saving = false
    }
}

// MARK: Link health

struct AdminLinkHealth: View {
    @Environment(AppModel.self) private var model
    @State private var report: JSONValue?
    @State private var none = false

    private var status: String? { report?["status"]?.string }

    var body: some View {
        List {
            Section {
                Text("Checks every address in the sitemap and every external link in published community content.")
                    .foregroundStyle(Color.subtle)
                Button(status == "running" ? "Checking…" : "Run link check") { Task { await start() } }
                    .disabled(status == "running")
            }
            if none || report == nil || status == "none" {
                Text("No check has been run yet.").foregroundStyle(Color.subtle)
            } else if status == "failed" {
                Text("The last check failed: \(report?["error"]?.string ?? "")").foregroundStyle(.red)
            } else if status == "running" {
                Text("Checking… this page updates every 5 seconds.")
            } else if let r = report, status == "complete" {
                Section {
                    Text("Last run \(TimeText.dateTime(r["finished_at"]?.string)): \(fmt(r["checked"]?.int ?? 0)) checked, \(fmt(r["broken_count"]?.int ?? 0)) broken, \(fmt(r["redirect_count"]?.int ?? 0)) redirecting\(r["truncated"]?.bool == true ? " (first 500 only)" : "").")
                }
                linkSection("Broken links", r["broken"]?.array ?? [])
                linkSection("Redirects", r["redirects"]?.array ?? [])
            }
        }
        .task { await poll() }
    }

    @ViewBuilder private func linkSection(_ title: String, _ list: [JSONValue]) -> some View {
        if !list.isEmpty {
            Section(title) {
                ForEach(list.indices, id: \.self) { i in
                    let e = list[i]
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e["url"]?.string ?? "").font(.footnote.monospaced())
                        Text("Found in \(e["source"]?.string ?? "?") · \(e["status"]?.string ?? e["error"]?.string ?? "")\(e["location"]?.string.map { " → \($0)" } ?? "")")
                            .font(.caption).foregroundStyle(Color.subtle)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func load() async {
        do { report = try await model.api.adminLinkCheck(); none = false } catch { report = nil; none = true }
    }

    /// Loads the latest report and refreshes every 5 seconds while a check is running.
    private func poll() async {
        await load()
        while status == "running", !Task.isCancelled {
            try? await Task.sleep(for: .seconds(5))
            await load()
        }
    }

    private func start() async {
        do {
            try await model.api.adminStartLinkCheck()
            model.show("Link check started")
            await poll()
        } catch { model.show("Could not start the check: " + errorText(error)) }
    }
}
