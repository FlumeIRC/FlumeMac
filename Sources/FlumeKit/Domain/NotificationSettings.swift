import Foundation

public struct NotificationSettings: Codable, Equatable, Hashable, Sendable {
    public var isEnabled: Bool
    public var highlightsMentions: Bool
    public var highlightsDirectMessages: Bool
    public var keywords: [String]
    public var mutedSenders: [String]
    public var channelOverrides: [ChannelNotificationOverride]

    public init(
        isEnabled: Bool = true,
        highlightsMentions: Bool = true,
        highlightsDirectMessages: Bool = true,
        keywords: [String] = [],
        mutedSenders: [String] = [],
        channelOverrides: [ChannelNotificationOverride] = []
    ) {
        self.isEnabled = isEnabled
        self.highlightsMentions = highlightsMentions
        self.highlightsDirectMessages = highlightsDirectMessages
        self.keywords = Self.normalizedList(keywords)
        self.mutedSenders = Self.normalizedList(mutedSenders)
        self.channelOverrides = Self.normalizedOverrides(channelOverrides)
    }

    private enum CodingKeys: String, CodingKey {
        case isEnabled
        case highlightsMentions
        case highlightsDirectMessages
        case keywords
        case mutedSenders
        case channelOverrides
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            isEnabled: try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true,
            highlightsMentions: try container.decodeIfPresent(Bool.self, forKey: .highlightsMentions) ?? true,
            highlightsDirectMessages: try container.decodeIfPresent(Bool.self, forKey: .highlightsDirectMessages) ?? true,
            keywords: try container.decodeIfPresent([String].self, forKey: .keywords) ?? [],
            mutedSenders: try container.decodeIfPresent([String].self, forKey: .mutedSenders) ?? [],
            channelOverrides: try container.decodeIfPresent([ChannelNotificationOverride].self, forKey: .channelOverrides) ?? []
        )
    }

    public func channelMode(networkID: UUID?, bufferID: UUID?) -> ChannelNotificationMode {
        guard let networkID, let bufferID else {
            return .default
        }
        return channelOverrides.first {
            $0.networkID == networkID && $0.bufferID == bufferID
        }?.mode ?? .default
    }

    public mutating func setChannelMode(_ mode: ChannelNotificationMode, networkID: UUID, bufferID: UUID) {
        channelOverrides.removeAll {
            $0.networkID == networkID && $0.bufferID == bufferID
        }
        if mode != .default {
            channelOverrides.append(ChannelNotificationOverride(networkID: networkID, bufferID: bufferID, mode: mode))
        }
        channelOverrides = Self.normalizedOverrides(channelOverrides)
    }

    public func shouldCountUnread(networkID: UUID?, bufferID: UUID?) -> Bool {
        channelMode(networkID: networkID, bufferID: bufferID) != .muted
    }

    public func shouldHighlight(
        message: IRCMessage,
        ownNickname: String?,
        bufferKind: IRCBufferKind,
        networkID: UUID? = nil,
        bufferID: UUID? = nil
    ) -> Bool {
        guard isEnabled, message.kind == .privmsg || message.kind == .action else {
            return false
        }

        let channelMode = channelMode(networkID: networkID, bufferID: bufferID)
        if channelMode == .muted {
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

        if channelMode == .mentionsOnly {
            return false
        }

        if keywords.contains(where: { keyword in
            normalizedBody.localizedCaseInsensitiveContains(keyword)
        }) {
            return true
        }

        if channelMode == .allMessages, normalizedSender != "server" {
            return true
        }

        return false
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

    private static func normalizedOverrides(_ overrides: [ChannelNotificationOverride]) -> [ChannelNotificationOverride] {
        var seen = Set<String>()
        return overrides.compactMap { override in
            guard override.mode != .default else {
                return nil
            }
            let key = "\(override.networkID.uuidString):\(override.bufferID.uuidString)"
            guard seen.insert(key).inserted else {
                return nil
            }
            return override
        }
    }
}

public struct ChannelNotificationOverride: Codable, Equatable, Hashable, Sendable {
    public var networkID: UUID
    public var bufferID: UUID
    public var mode: ChannelNotificationMode

    public init(networkID: UUID, bufferID: UUID, mode: ChannelNotificationMode) {
        self.networkID = networkID
        self.bufferID = bufferID
        self.mode = mode
    }
}

public enum ChannelNotificationMode: String, CaseIterable, Codable, Hashable, Sendable {
    case `default`
    case allMessages
    case mentionsOnly
    case muted

    public var title: String {
        switch self {
        case .default:
            "Default"
        case .allMessages:
            "All Messages"
        case .mentionsOnly:
            "Mentions Only"
        case .muted:
            "Muted"
        }
    }
}
