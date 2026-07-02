import Foundation

public struct IRCCapability: Codable, Hashable, Identifiable, Sendable {
    public var name: String
    public var value: String?

    public var id: String { name }

    public init(name: String, value: String? = nil) {
        self.name = name.lowercased()
        self.value = value
    }
}

public enum IRCCapabilityName {
    public static let accountNotify = "account-notify"
    public static let accountTag = "account-tag"
    public static let awayNotify = "away-notify"
    public static let batch = "batch"
    public static let capNotify = "cap-notify"
    public static let chghost = "chghost"
    public static let echoMessage = "echo-message"
    public static let extendedJoin = "extended-join"
    public static let inviteNotify = "invite-notify"
    public static let labeledResponse = "labeled-response"
    public static let messageTags = "message-tags"
    public static let multiPrefix = "multi-prefix"
    public static let sasl = "sasl"
    public static let serverTime = "server-time"
    public static let setname = "setname"
    public static let standardReplies = "standard-replies"
    public static let userhostInNames = "userhost-in-names"
}

public struct IRCCapabilityProfile: Codable, Hashable, Sendable {
    public var requested: [String]
    public var available: [IRCCapability]
    public var acknowledged: Set<String>
    public var rejected: Set<String>

    public init(
        requested: [String] = Self.modernDefaults,
        available: [IRCCapability] = [],
        acknowledged: Set<String> = [],
        rejected: Set<String> = []
    ) {
        self.requested = Self.normalized(requested)
        self.available = available
        self.acknowledged = Set(acknowledged.map { $0.lowercased() })
        self.rejected = Set(rejected.map { $0.lowercased() })
    }

    public static let modernDefaults: [String] = [
        IRCCapabilityName.serverTime,
        IRCCapabilityName.messageTags,
        IRCCapabilityName.accountNotify,
        IRCCapabilityName.accountTag,
        IRCCapabilityName.awayNotify,
        IRCCapabilityName.chghost,
        IRCCapabilityName.echoMessage,
        IRCCapabilityName.extendedJoin,
        IRCCapabilityName.inviteNotify,
        IRCCapabilityName.multiPrefix,
        IRCCapabilityName.userhostInNames,
        IRCCapabilityName.capNotify,
        IRCCapabilityName.batch,
        IRCCapabilityName.setname,
        IRCCapabilityName.standardReplies
    ]

    public static let supported: Set<String> = Set(modernDefaults + [IRCCapabilityName.sasl])

    public mutating func updateAvailable(_ capabilities: [IRCCapability]) {
        var merged = Dictionary(uniqueKeysWithValues: available.map { ($0.name, $0) })
        for capability in capabilities {
            merged[capability.name] = capability
        }
        available = merged.values.sorted { $0.name < $1.name }
    }

    public mutating func acknowledge(_ names: [String]) {
        for name in Self.normalized(names) {
            acknowledged.insert(name)
            rejected.remove(name)
        }
    }

    public mutating func reject(_ names: [String]) {
        for name in Self.normalized(names) {
            rejected.insert(name)
            acknowledged.remove(name)
        }
    }

    public static func parseList(_ source: String) -> [IRCCapability] {
        source
            .split(separator: " ")
            .map { token in
                let parts = token.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                let name = String(parts[0]).lowercased()
                let value = parts.count == 2 ? String(parts[1]) : nil
                return IRCCapability(name: name, value: value)
            }
    }

    public static func names(from source: String) -> [String] {
        parseList(source).map(\.name)
    }

    public static func normalized(_ names: [String]) -> [String] {
        var seen = Set<String>()
        return names
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
            .filter { seen.insert($0).inserted }
    }

    public static func supportedNames(from names: [String]) -> [String] {
        normalized(names).filter { supported.contains($0) }
    }
}
