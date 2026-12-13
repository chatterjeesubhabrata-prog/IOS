import Foundation
import Combine
import Observation

enum RealtimeEvent {
    case newMessage(ChatMessage)
    case notification(AppNotification?)
    /// Ticks for messages I sent: status is "delivered" or "read".
    case messageStatus(status: String, ids: [String], peerId: String?)
    case newGroupMessage(GroupMessage)
    case groupReceipt(kind: String, groupId: String, ids: [String], userId: String)
    case groupUpdated(String)
}

/**
 * Same WebSocket as the website and the Android app: /api/ws/{userId}?token=JWT with
 * initial_presence, presence, typing, new_message, message_status, group and notification
 * events. Reconnects with backoff while the app is open.
 */
@MainActor
@Observable
final class Realtime {
    var online: Set<String> = []
    var typing: [String: Bool] = [:]
    private(set) var connected = false

    @ObservationIgnored let events = PassthroughSubject<RealtimeEvent, Never>()
    @ObservationIgnored var onAuthRejected: (@MainActor () -> Void)?
    @ObservationIgnored var onConnected: (@MainActor () -> Void)?

    @ObservationIgnored private var task: URLSessionWebSocketTask?
    @ObservationIgnored private var userId: String?
    @ObservationIgnored private var token: String?
    @ObservationIgnored private var attempts = 0
    @ObservationIgnored private var reconnectTask: Task<Void, Never>?
    @ObservationIgnored private let session = URLSession(configuration: .default)

    func connect(userId: String, token: String) {
        if self.userId == userId, self.token == token, task != nil { return }
        disconnect()
        self.userId = userId
        self.token = token
        open()
    }

    func disconnect() {
        reconnectTask?.cancel()
        userId = nil
        token = nil
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        connected = false
        online = []
        typing = [:]
    }

    /// Reconnects now if the socket dropped (e.g. when the app comes back to the foreground).
    func ensureConnected() {
        if task == nil, userId != nil { reconnectTask?.cancel(); attempts = 0; open() }
    }

    func sendRead(peerId: String) { send(["type": "read", "peer_id": peerId]) }
    func sendGroupRead(groupId: String) { send(["type": "group_read", "group_id": groupId]) }
    func sendTyping(to recipientId: String, _ isTyping: Bool) {
        send(["type": "typing", "recipient_id": recipientId, "is_typing": isTyping])
    }

    private func send(_ obj: [String: Any]) {
        guard let task, let data = try? JSONSerialization.data(withJSONObject: obj),
              let text = String(data: data, encoding: .utf8) else { return }
        task.send(.string(text)) { _ in }
    }

    private func open() {
        guard let uid = userId, let tok = token,
              var comps = URLComponents(string: "\(AppConfig.wsBase)/api/ws/\(uid)") else { return }
        comps.queryItems = [URLQueryItem(name: "token", value: tok)]
        guard let url = comps.url else { return }
        let t = session.webSocketTask(with: url)
        task = t
        t.resume()
        receive(t)
    }

    private func receive(_ t: URLSessionWebSocketTask) {
        t.receive { [weak self] result in
            Task { @MainActor in
                guard let self, self.task === t else { return }
                switch result {
                case .success(let msg):
                    if !self.connected { self.connected = true; self.attempts = 0; self.onConnected?() }
                    switch msg {
                    case .string(let s): self.handle(s)
                    case .data(let d): self.handle(String(decoding: d, as: UTF8.self))
                    @unknown default: break
                    }
                    self.receive(t)
                case .failure:
                    let status = (t.response as? HTTPURLResponse)?.statusCode ?? 0
                    let code = t.closeCode.rawValue
                    self.dropped(authRejected: code == 4001 || code == 4003 || status == 401 || status == 403)
                }
            }
        }
    }

    private func dropped(authRejected: Bool) {
        task = nil
        connected = false
        guard userId != nil else { return } // logged out
        if authRejected { onAuthRejected?(); return }
        reconnectTask?.cancel()
        let delay = min(30.0, pow(2.0, Double(min(attempts, 5))))
        attempts += 1
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.open()
        }
    }

    func handle(_ text: String) {
        guard let obj = JSONValue.parse(text) else { return }
        switch obj["type"]?.string {
        case "initial_presence":
            online = Set(obj["online_users"]?.array.compactMap(\.string) ?? [])
        case "presence":
            guard let uid = obj["user_id"]?.string else { return }
            if obj["status"]?.string == "online" { online.insert(uid) } else { online.remove(uid) }
        case "typing":
            guard let sender = obj["sender_id"]?.string else { return }
            typing[sender] = obj["is_typing"]?.bool ?? false
        case "new_message":
            guard let m = obj["message"]?.decode(ChatMessage.self) else { return }
            typing[m.senderId] = false
            events.send(.newMessage(m))
            send(["type": "delivered", "message_ids": [m.id]]) // two grey ticks for the sender
        case "message_status":
            guard let status = obj["status"]?.string else { return }
            events.send(.messageStatus(status: status, ids: obj["message_ids"]?.array.compactMap(\.string) ?? [], peerId: obj["peer_id"]?.string))
        case "new_group_message":
            guard let m = obj["message"]?.decode(GroupMessage.self) else { return }
            events.send(.newGroupMessage(m))
            if m.senderId != userId { send(["type": "group_delivered", "group_id": m.groupId, "message_ids": [m.id]]) }
        case "group_receipt":
            guard let kind = obj["kind"]?.string, let gid = obj["group_id"]?.string else { return }
            events.send(.groupReceipt(kind: kind, groupId: gid, ids: obj["message_ids"]?.array.compactMap(\.string) ?? [], userId: obj["user_id"]?.string ?? ""))
        case "group_updated":
            if let gid = obj["group_id"]?.string { events.send(.groupUpdated(gid)) }
        case "notification":
            events.send(.notification(obj["notification"]?.decode(AppNotification.self)))
        default:
            break
        }
    }
}
