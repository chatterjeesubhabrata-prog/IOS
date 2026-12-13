import Foundation

/// Post content is TipTap HTML (see frontend/src/components/PostEditor.jsx).
enum RichText {
    private static func regex(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: [.caseInsensitive]) }
    private static let imgRe = regex(#"<img[^>]*\ssrc\s*=\s*["']([^"']+)["']"#)
    private static let mentionRe = regex(#"<span[^>]*data-type=["']mention["'][^>]*>"#)
    private static let dataIdRe = regex(#"data-id=["']([^"']*)["']"#)
    private static let dataLabelRe = regex(#"data-label=["']([^"']*)["']"#)
    private static let tagRe = regex(#"<[^>]+>"#)
    private static let brRe = regex(#"<br\s*/?>"#)
    private static let blockEndRe = regex(#"</(p|div|h[1-6]|li|blockquote)>"#)
    private static let manyNewlines = try! NSRegularExpression(pattern: #"\n{3,}"#)
    /// "#tag" in user text (not inside words, URLs or HTML entities); must contain a letter.
    private static let hashtagExtract = try! NSRegularExpression(pattern: #"(?:^|[^\p{L}\p{N}_&/#])#(?=[\p{L}\p{N}_]*\p{L})([\p{L}\p{N}_]{1,50})"#)
    static let hashtagInText = try! NSRegularExpression(pattern: #"(?<![\p{L}\p{N}_&/#])#([\p{L}\p{N}_]{1,50})"#)
    static let urlRe = try! NSRegularExpression(pattern: #"https?://[^\s<>"']+"#)

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// Same shape TipTap produces: one <p> per paragraph, <br> for line breaks.
    static func toHTML(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let paragraphs = trimmed.replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .newlines) }
            .filter { !$0.isEmpty }
        return paragraphs.map { "<p>" + escape($0).replacingOccurrences(of: "\n", with: "<br>") + "</p>" }.joined()
    }

    private static func replace(_ re: NSRegularExpression, in s: String, with t: String) -> String {
        re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: t)
    }

    private static func groups(_ re: NSRegularExpression, in s: String) -> [String] {
        re.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { m in
            Range(m.range(at: 1), in: s).map { String(s[$0]) }
        }
    }

    /// Plain text of HTML content (or the text itself when it isn't HTML).
    static func plain(_ html: String?) -> String {
        guard let html, !html.isEmpty else { return "" }
        guard html.contains("<") && html.contains(">") else { return html.trimmingCharacters(in: .whitespacesAndNewlines) }
        var s = replace(brRe, in: html, with: "\n")
        s = replace(blockEndRe, in: s, with: "\n\n")
        s = replace(tagRe, in: s, with: "")
        s = decodeEntities(s)
        s = replace(manyNewlines, in: s, with: "\n\n")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func decodeEntities(_ s: String) -> String {
        var out = s
        for (k, v) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&#x27;", "'"), ("&apos;", "'")] {
            out = out.replacingOccurrences(of: k, with: v)
        }
        return out.replacingOccurrences(of: "&amp;", with: "&") // last, so "&amp;lt;" stays "&lt;"
    }

    static func images(_ html: String?) -> [URL] {
        guard let html else { return [] }
        return groups(imgRe, in: html).filter { $0.hasPrefix("https://") }.compactMap(URL.init(string:))
    }

    /// (member id, name) for each @mention in the content.
    static func mentions(_ html: String?) -> [(id: String, name: String)] {
        guard let html else { return [] }
        return mentionRe.matches(in: html, range: NSRange(html.startIndex..., in: html)).compactMap { m in
            guard let r = Range(m.range, in: html) else { return nil }
            let tag = String(html[r])
            guard let id = groups(dataIdRe, in: tag).first, let name = groups(dataLabelRe, in: tag).first, !name.isEmpty else { return nil }
            return (id, name)
        }
    }

    /// Hashtags typed in a new post, lowercased and without duplicates (max 10).
    static func hashtags(in text: String) -> [String] {
        var seen: [String] = []
        for t in groups(hashtagExtract, in: text).map({ $0.lowercased() }) where !seen.contains(t) { seen.append(t) }
        return Array(seen.prefix(10))
    }

    /// Text with #hashtags, @mentions and web links made tappable (myenab:// links are handled in-app).
    static func attributed(_ text: String, mentions: [(id: String, name: String)] = []) -> AttributedString {
        var a = AttributedString(text)
        let ns = text as NSString
        for m in urlRe.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            if let r = Range(m.range, in: text), let ar = Range(r, in: a), let url = URL(string: String(text[r])) { a[ar].link = url }
        }
        for m in hashtagInText.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard let r = Range(m.range, in: text), let tagR = Range(m.range(at: 1), in: text), let ar = Range(r, in: a) else { continue }
            let tag = String(text[tagR]).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""
            if a[ar].link == nil, let url = URL(string: "myenab://hashtag/\(tag)") { a[ar].link = url }
        }
        for (id, name) in mentions {
            if let r = text.range(of: "@" + name), let ar = Range(r, in: a), let url = URL(string: "myenab://profile/\(id)") { a[ar].link = url }
        }
        return a
    }
}

enum TimeText {
    private static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    private static let whole: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f
    }()
    private static let fracRe = try! NSRegularExpression(pattern: #"\.(\d{1,3})\d*"#)
    private static let zoneRe = try! NSRegularExpression(pattern: #"(Z|[+-]\d{2}:?\d{2})$"#)

    /// Parses the server's ISO times: microseconds are trimmed and a missing zone means UTC.
    static func parse(_ iso: String?) -> Date? {
        guard var s = iso?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        s = s.replacingOccurrences(of: " ", with: "T")
        s = fracRe.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: ".$1")
        if zoneRe.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) == nil { s += "Z" }
        return fractional.date(from: s) ?? whole.date(from: s)
    }

    /// Short form for display: "now", "5m", "3h", "2d", "4w", "1y".
    static func ago(_ iso: String?, now: Date = Date()) -> String {
        guard let d = parse(iso) else { return "" }
        let diff = Int(now.timeIntervalSince(d))
        switch diff {
        case ..<60: return "now"
        case ..<3600: return "\(diff / 60)m"
        case ..<86400: return "\(diff / 3600)h"
        case ..<(7 * 86400): return "\(diff / 86400)d"
        case ..<(52 * 7 * 86400): return "\(diff / (7 * 86400))w"
        default: return "\(diff / (365 * 86400))y"
        }
    }

    /// Long form for VoiceOver, e.g. "2 hours ago".
    static func agoLong(_ iso: String?, now: Date = Date()) -> String {
        guard let d = parse(iso) else { return "" }
        let diff = Int(now.timeIntervalSince(d))
        func p(_ n: Int, _ unit: String) -> String { "\(n) \(unit)\(n == 1 ? "" : "s") ago" }
        switch diff {
        case ..<60: return "just now"
        case ..<3600: return p(diff / 60, "minute")
        case ..<86400: return p(diff / 3600, "hour")
        case ..<(7 * 86400): return p(diff / 86400, "day")
        case ..<(52 * 7 * 86400): return p(diff / (7 * 86400), "week")
        default: return p(diff / (365 * 86400), "year")
        }
    }

    static func clock(_ iso: String?) -> String {
        guard let d = parse(iso) else { return "" }
        return d.formatted(date: .omitted, time: .shortened)
    }

    static func dateTime(_ iso: String?) -> String {
        guard let d = parse(iso) else { return iso ?? "" }
        return d.formatted(date: .abbreviated, time: .shortened)
    }
}

/// A value and its label (category, type, reason…).
struct Choice: Hashable, Identifiable {
    let key: String
    let label: String
    init(_ key: String, _ label: String) { self.key = key; self.label = label }
    var id: String { key }
}

struct Reaction: Hashable, Identifiable {
    let key: String
    let emoji: String
    let label: String
    var id: String { key }
}

enum Labels {
    static let reactions: [Reaction] = [
        Reaction(key: "like", emoji: "👍", label: "Like"), Reaction(key: "love", emoji: "❤️", label: "Love"), Reaction(key: "insightful", emoji: "💡", label: "Insightful"),
        Reaction(key: "celebrate", emoji: "🎉", label: "Celebrate"), Reaction(key: "curious", emoji: "🤔", label: "Curious"),
    ]
    static func reactionLabel(_ k: String?) -> String { reactions.first { $0.key == k }?.label ?? "Like" }
    static func reactionEmoji(_ k: String?) -> String { reactions.first { $0.key == k }?.emoji ?? "👍" }

    static let forumCategories: [Choice] = [
        Choice("general", "General Discussion"), Choice("support", "Support & Advice"), Choice("accessibility", "Accessibility"),
        Choice("employment", "Employment"), Choice("healthcare", "Healthcare"), Choice("relationships", "Relationships"),
        Choice("technology", "Technology & Tools"), Choice("advocacy", "Advocacy & Rights"),
    ]
    static let eventTypes: [Choice] = [
        Choice("workshop", "Workshop"), Choice("support_group", "Support Group"), Choice("webinar", "Webinar"), Choice("conference", "Conference"),
        Choice("social", "Social Meetup"), Choice("training", "Training"), Choice("advocacy", "Advocacy Event"),
    ]
    static let resourceCategories: [Choice] = [
        Choice("guide", "Guides & How-Tos"), Choice("rights", "Rights & Legal"), Choice("health", "Health & Wellness"),
        Choice("technology", "Technology & Tools"), Choice("employment", "Employment"), Choice("education", "Education"), Choice("accessibility", "Accessibility"),
    ]
    static let userTypes: [Choice] = [
        Choice("individual_disabled", "Individual with Disability"), Choice("volunteer", "Volunteer"), Choice("service_provider", "Service Provider"),
        Choice("ngo", "NGO / Non-Profit"), Choice("caregiver", "Caregiver / Family Member"),
    ]
    static let disabilityCategories: [Choice] = [
        Choice("physical", "Physical"), Choice("cognitive", "Cognitive / Neurodivergent"), Choice("invisible", "Invisible / Undiagnosed"),
        Choice("psychiatric", "Psychiatric / Emotional"), Choice("sensory", "Sensory"), Choice("prefer_not_to_say", "Prefer not to say"),
    ]
    static let reportReasons: [Choice] = [
        Choice("harassment", "Harassment, bullying or hate"), Choice("ableism", "Ableist or discriminatory content"),
        Choice("spam", "Spam or scam"), Choice("sexual", "Sexual or inappropriate content"),
        Choice("violence", "Violence, threats or self-harm"), Choice("misinformation", "Harmful medical misinformation"),
        Choice("impersonation", "Fake account or impersonation"), Choice("privacy", "Shares my private information"),
        Choice("other", "Something else"),
    ]
    static let communityRules: [Choice] = [
        Choice("Be respectful", "No harassment, bullying, hate speech, slurs or ableist language. Disagree with ideas, not people."),
        Choice("Keep it safe", "No threats, violence, or content that encourages self-harm. No sexual content or nudity."),
        Choice("Protect privacy", "Don't share anyone's personal, medical or contact details without their permission."),
        Choice("Be honest", "No spam, scams, fake accounts or impersonation. Don't present unproven treatments as medical advice."),
        Choice("Be accessible", "Add descriptions to images where you can and use plain language, so everyone can take part."),
    ]

    static func label(_ list: [Choice], _ v: String?) -> String {
        guard let v, !v.isEmpty else { return "" }
        return list.first { $0.key == v }?.label ?? v.replacingOccurrences(of: "_", with: " ").capitalized
    }
}
