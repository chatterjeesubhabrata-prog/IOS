import SwiftUI

/// Round picture, or the first letter of the name on a colour that keeps 4.5:1 contrast.
/// Hidden from VoiceOver: the name is always next to it.
struct AvatarView: View {
    let name: String
    var url: String? = nil
    var size: CGFloat = 44

    private static let palette: [Color] = [
        Color(red: 0.11, green: 0.31, blue: 0.62), Color(red: 0.45, green: 0.16, blue: 0.51),
        Color(red: 0.0, green: 0.43, blue: 0.24), Color(red: 0.66, green: 0.15, blue: 0.12),
        Color(red: 0.36, green: 0.29, blue: 0.0), Color(red: 0.2, green: 0.25, blue: 0.33),
    ]

    var body: some View {
        let initial = name.trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased() } ?? "?"
        let color = Self.palette[name.unicodeScalars.reduce(0) { ($0 &+ Int($1.value)) & 0xFFFF } % Self.palette.count]
        Group {
            if let url, url.hasPrefix("https://"), let u = URL(string: url) {
                AsyncImage(url: u) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                    else { Circle().fill(color).overlay(Text(initial).foregroundStyle(.white)) }
                }
            } else {
                Circle().fill(color)
                    .overlay(Text(initial).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.white))
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

struct ErrorStateView: View {
    let message: String
    var retry: (() async -> Void)? = nil

    var body: some View {
        ContentUnavailableView {
            Label("Something went wrong", systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            if let retry {
                Button("Try again") { Task { await retry() } }
                    .buttonStyle(.borderedProminent)
            }
        }
    }
}

/// Shows a spinner, an error with "Try again", or the content.
struct Loadable<T, Content: View>: View {
    let value: T?
    let error: String?
    let retry: () async -> Void
    @ViewBuilder let content: (T) -> Content

    var body: some View {
        if let value {
            content(value)
        } else if let error {
            ErrorStateView(message: error, retry: retry)
        } else {
            ProgressView("Loading…").frame(maxWidth: .infinity, maxHeight: .infinity).padding(.top, 40)
        }
    }
}

/// Small rounded label, e.g. a category.
struct Chip: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.caption)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Color.secondary.opacity(0.15), in: Capsule())
    }
}

/// Text field + send button pinned to the bottom of a screen.
struct Composer: View {
    let placeholder: String
    @Binding var text: String
    var sending: Bool = false
    var onChange: ((String) -> Void)? = nil
    let send: () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField(placeholder, text: $text, axis: .vertical)
                .lineLimit(1...5)
                .textFieldStyle(.roundedBorder)
                .onChange(of: text) { _, new in onChange?(new) }
            Button(action: send) {
                Image(systemName: "paperplane.fill")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .disabled(sending || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("Send")
        }
        .padding(.horizontal).padding(.vertical, 8)
        .background(.bar)
    }
}

/// Opens a website page in Safari.
struct WebLinkRow: View {
    let title: String
    let path: String
    var systemImage: String = "safari"
    var body: some View {
        Link(destination: AppConfig.web(path)) {
            Label(title, systemImage: systemImage)
        }
        .accessibilityHint("Opens the MyEnAb website")
    }
}

/// Section heading for forms and lists: full-contrast text, not shouted in capitals, and a
/// VoiceOver heading (the system default is pale grey capitals, which fails Apple's contrast audit).
struct SectionTitle: View {
    private let text: Text
    init(_ key: LocalizedStringKey) { text = Text(key) }
    @_disfavoredOverload init<S: StringProtocol>(_ s: S) { text = Text(s) }
    var body: some View {
        // An explicit colour: inside a Form header `.primary` follows the header's grey style.
        text.font(.subheadline.weight(.semibold))
            .foregroundStyle(Color(uiColor: .label))
            .textCase(nil)
            .accessibilityAddTraits(.isHeader)
    }
}
