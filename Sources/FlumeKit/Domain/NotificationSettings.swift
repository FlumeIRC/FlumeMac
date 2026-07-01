import Foundation

public struct NotificationSettings: Codable, Equatable, Hashable, Sendable {
    public var isEnabled: Bool
    public var highlightsMentions: Bool
    public var highlightsDirectMessages: Bool
    public var keywords: [String]
    public var mutedSenders: [String]

    public init(
        isEnabled: Bool = true,
        highlightsMentions: Bool = true,
        highlightsDirectMessages: Bool = true,
        keywords: [String] = [],
        mutedSenders: [String] = []
    ) {
        self.isEnabled = isEnabled
        self.highlightsMentions = highlightsMentions
        self.highlightsDirectMessages = highlightsDirectMessages
        self.keywords = Self.normalizedList(keywords)
        self.mutedSenders = Self.normalizedList(mutedSenders)
    }

    public func shouldHighlight(message: IRCMessage, ownNickname: String?, bufferKind: IRCBufferKind) -> Bool {
        guard isEnabled, message.kind == .privmsg || message.kind == .action else {
            return false
        }

        let normalizedSender = message.sender.lowercased()
        if mutedSenders.contains(normalizedSender) {
            return false
        }

        let normalizedOwnNickname = ownNickname?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let normalizedOwnNickname, normalizedSender == normalizedOwnNickname {
            return false
        }

        if highlightsDirectMessages, bufferKind == .query {
            return true
        }

        let normalizedBody = message.body.lowercased()
        if highlightsMentions, let normalizedOwnNickname, containsToken(normalizedOwnNickname, in: normalizedBody) {
            return true
        }

        return keywords.contains { keyword in
            normalizedBody.localizedCaseInsensitiveContains(keyword)
        }
    }

    private func containsToken(_ token: String, in body: String) -> Bool {
        let delimiters = CharacterSet.alphanumerics.inverted
        return body
            .components(separatedBy: delimiters)
            .contains(token)
    }

    private static func normalizedList(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.compactMap { value in
            let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !normalized.isEmpty, seen.insert(normalized).inserted else {
                return nil
            }
            return normalized
        }
    }
}
