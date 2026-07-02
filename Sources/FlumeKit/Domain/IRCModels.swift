import Foundation

public struct IRCNetwork: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var serverAddress: String
    public var serverConfiguration: IRCServerConfiguration?
    public var capabilityProfile: IRCCapabilityProfile
    public var serverFeatures: IRCServerFeatures
    public var connectionState: ConnectionState
    public var buffers: [IRCBuffer]
    public var unreadCount: Int

    public init(
        id: UUID = UUID(),
        name: String,
        serverAddress: String,
        serverConfiguration: IRCServerConfiguration? = nil,
        capabilityProfile: IRCCapabilityProfile = IRCCapabilityProfile(),
        serverFeatures: IRCServerFeatures = IRCServerFeatures(),
        connectionState: ConnectionState,
        buffers: [IRCBuffer],
        unreadCount: Int = 0
    ) {
        self.id = id
        self.name = name
        self.serverAddress = serverAddress
        self.serverConfiguration = serverConfiguration
        self.capabilityProfile = capabilityProfile
        self.serverFeatures = serverFeatures
        self.connectionState = connectionState
        self.buffers = buffers
        self.unreadCount = unreadCount
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case serverAddress
        case serverConfiguration
        case capabilityProfile
        case serverFeatures
        case connectionState
        case buffers
        case unreadCount
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        serverAddress = try container.decode(String.self, forKey: .serverAddress)
        serverConfiguration = try container.decodeIfPresent(IRCServerConfiguration.self, forKey: .serverConfiguration)
        capabilityProfile = try container.decodeIfPresent(IRCCapabilityProfile.self, forKey: .capabilityProfile)
            ?? serverConfiguration.map { IRCCapabilityProfile(requested: $0.requestedCapabilities) }
            ?? IRCCapabilityProfile()
        serverFeatures = try container.decodeIfPresent(IRCServerFeatures.self, forKey: .serverFeatures) ?? IRCServerFeatures()
        connectionState = try container.decode(ConnectionState.self, forKey: .connectionState)
        buffers = try container.decode([IRCBuffer].self, forKey: .buffers)
        unreadCount = try container.decodeIfPresent(Int.self, forKey: .unreadCount) ?? 0
    }
}

public enum ConnectionState: String, Codable, Hashable, Sendable {
    case connected = "Connected"
    case connecting = "Connecting"
    case disconnected = "Disconnected"
}

public struct IRCBuffer: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var kind: IRCBufferKind
    public var name: String
    public var topic: String
    public var messages: [IRCMessage]
    public var members: [ChannelMember]
    public var unreadCount: Int
    public var isJoined: Bool

    public init(
        id: UUID = UUID(),
        kind: IRCBufferKind,
        name: String,
        topic: String,
        messages: [IRCMessage],
        members: [ChannelMember],
        unreadCount: Int = 0,
        isJoined: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.name = name
        self.topic = topic
        self.messages = messages
        self.members = members
        self.unreadCount = unreadCount
        self.isJoined = isJoined
    }

    private enum CodingKeys: String, CodingKey {
        case id, kind, name, topic, messages, members, unreadCount, isJoined
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        kind = try container.decode(IRCBufferKind.self, forKey: .kind)
        name = try container.decode(String.self, forKey: .name)
        topic = try container.decode(String.self, forKey: .topic)
        messages = try container.decode([IRCMessage].self, forKey: .messages)
        members = try container.decode([ChannelMember].self, forKey: .members)
        unreadCount = try container.decodeIfPresent(Int.self, forKey: .unreadCount) ?? 0
        isJoined = try container.decodeIfPresent(Bool.self, forKey: .isJoined) ?? false
    }
}

public enum IRCBufferKind: String, Codable, Hashable, Sendable {
    case status
    case channel
    case query
}

public struct IRCMessage: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var kind: IRCMessageKind
    public var sender: String
    public var body: String
    public var timestamp: Date
    public var account: String?
    public var tags: [String: String?]
    public var isHighlighted: Bool
    public var batch: IRCBatchReference?
    public var label: String?
    public var clientOnlyTags: [String: String]

    public init(
        id: UUID = UUID(),
        kind: IRCMessageKind,
        sender: String,
        body: String,
        timestamp: Date,
        account: String? = nil,
        tags: [String: String?] = [:],
        isHighlighted: Bool = false,
        batch: IRCBatchReference? = nil,
        label: String? = nil,
        clientOnlyTags: [String: String] = [:]
    ) {
        self.id = id
        self.kind = kind
        self.sender = sender
        self.body = body
        self.timestamp = timestamp
        self.account = account
        self.tags = tags
        self.isHighlighted = isHighlighted
        self.batch = batch
        self.label = label
        self.clientOnlyTags = clientOnlyTags
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case kind
        case sender
        case body
        case timestamp
        case account
        case tags
        case isHighlighted
        case batch
        case label
        case clientOnlyTags
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        kind = try container.decode(IRCMessageKind.self, forKey: .kind)
        sender = try container.decode(String.self, forKey: .sender)
        body = try container.decode(String.self, forKey: .body)
        timestamp = try container.decode(Date.self, forKey: .timestamp)
        account = try container.decodeIfPresent(String.self, forKey: .account)
        tags = try container.decodeIfPresent([String: String?].self, forKey: .tags) ?? [:]
        isHighlighted = try container.decodeIfPresent(Bool.self, forKey: .isHighlighted) ?? false
        batch = try container.decodeIfPresent(IRCBatchReference.self, forKey: .batch)
        label = try container.decodeIfPresent(String.self, forKey: .label)
        clientOnlyTags = try container.decodeIfPresent([String: String].self, forKey: .clientOnlyTags) ?? [:]
    }
}

public struct IRCBatchReference: Codable, Hashable, Sendable {
    public var id: String
    public var type: String?
    public var parameters: [String]

    public init(id: String, type: String? = nil, parameters: [String] = []) {
        self.id = id
        self.type = type
        self.parameters = parameters
    }
}

public enum IRCMessageKind: String, Codable, Hashable, Sendable {
    case privmsg = "privmsg"
    case notice = "notice"
    case serverNotice = "server_notice"
    case invite = "invite"
    case action = "action"
    case join = "join"
    case part = "part"
    case quit = "quit"
}

public struct ChannelMember: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var nick: String
    public var modes: Set<MemberMode>
    public var user: String?
    public var host: String?
    public var account: String?
    public var realName: String?
    public var isAway: Bool

    public init(
        id: UUID = UUID(),
        nick: String,
        mode: MemberMode,
        user: String? = nil,
        host: String? = nil,
        account: String? = nil,
        realName: String? = nil,
        isAway: Bool = false
    ) {
        self.id = id
        self.nick = nick
        modes = mode == .normal ? [] : [mode]
        self.user = user
        self.host = host
        self.account = account
        self.realName = realName
        self.isAway = isAway
    }

    public init(
        id: UUID = UUID(),
        nick: String,
        modes: Set<MemberMode>,
        user: String? = nil,
        host: String? = nil,
        account: String? = nil,
        realName: String? = nil,
        isAway: Bool = false
    ) {
        self.id = id
        self.nick = nick
        self.modes = modes.subtracting([.normal])
        self.user = user
        self.host = host
        self.account = account
        self.realName = realName
        self.isAway = isAway
    }

    public var mode: MemberMode {
        modes.max { $0.rank < $1.rank } ?? .normal
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case nick
        case mode
        case modes
        case user
        case host
        case account
        case realName
        case isAway
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        nick = try container.decode(String.self, forKey: .nick)
        if let decodedModes = try container.decodeIfPresent(Set<MemberMode>.self, forKey: .modes) {
            modes = decodedModes.subtracting([.normal])
        } else {
            let decodedMode = try container.decodeIfPresent(MemberMode.self, forKey: .mode) ?? .normal
            modes = decodedMode == .normal ? [] : [decodedMode]
        }
        user = try container.decodeIfPresent(String.self, forKey: .user)
        host = try container.decodeIfPresent(String.self, forKey: .host)
        account = try container.decodeIfPresent(String.self, forKey: .account)
        realName = try container.decodeIfPresent(String.self, forKey: .realName)
        isAway = try container.decodeIfPresent(Bool.self, forKey: .isAway) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(nick, forKey: .nick)
        try container.encode(mode, forKey: .mode)
        try container.encode(modes, forKey: .modes)
        try container.encodeIfPresent(user, forKey: .user)
        try container.encodeIfPresent(host, forKey: .host)
        try container.encodeIfPresent(account, forKey: .account)
        try container.encodeIfPresent(realName, forKey: .realName)
        try container.encode(isAway, forKey: .isAway)
    }
}

public enum MemberMode: String, Codable, Hashable, Sendable {
    case owner = "~"
    case admin = "&"
    case operatorUser = "@"
    case halfOperator = "%"
    case voiced = "+"
    case normal = ""
}
