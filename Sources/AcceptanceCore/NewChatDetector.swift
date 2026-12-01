public struct NewChatDetector: Sendable {
    private let startedAt: Int64
    private var shown: [String: Int64] = [:]

    public init(startedAt: Int64) {
        self.startedAt = startedAt
    }

    public mutating func newest(in chats: [CodexChat], now: Int64) -> CodexChat? {
        // Give slow title generation a chance without announcing an old chat on reactivation.
        let cutoff = max(startedAt, now - 180)
        shown = shown.filter { $0.value >= cutoff }
        let available = chats.filter { chat in
            guard let date = chat.createdAt, date >= cutoff else { return false }
            return chat.canRename && (chat.source == "vscode" || chat.source == "appServer")
        }
        let newest = available.filter { shown[$0.id] == nil }
            .max { ($0.createdAt ?? 0) < ($1.createdAt ?? 0) }
        for chat in available {
            shown[chat.id] = chat.createdAt
        }
        return newest
    }
}
