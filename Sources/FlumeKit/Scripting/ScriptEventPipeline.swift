import Foundation

public enum IRCEvent: Hashable, Sendable {
    case message(IRCMessage)
    case invite(network: String, channel: String, sender: String)
    case serverNotice(network: String, body: String)

    public var kind: ScriptEventKind {
        switch self {
        case .message(let message):
            switch message.kind {
            case .privmsg: .privmsg
            case .notice: .notice
            case .serverNotice: .serverNotice
            case .invite: .invite
            case .action: .action
            case .join: .join
            case .part: .part
            case .quit: .quit
            }
        case .invite:
            .invite
        case .serverNotice:
            .serverNotice
        }
    }

    public var text: String {
        switch self {
        case .message(let message):
            message.body
        case .invite(_, let channel, let sender):
            "\(sender) invited you to \(channel)"
        case .serverNotice(_, let body):
            body
        }
    }
}

public enum ScriptEventKind: String, CaseIterable, Codable, Hashable, Sendable {
    case privmsg
    case notice
    case serverNotice
    case invite
    case action
    case join
    case part
    case quit
}

public enum ScriptScope: Codable, Hashable, Sendable {
    case global
    case channel(networkID: UUID, bufferID: UUID)

    public func matches(networkID: UUID?, bufferID: UUID?) -> Bool {
        switch self {
        case .global:
            true
        case .channel(let expectedNetworkID, let expectedBufferID):
            networkID == expectedNetworkID && bufferID == expectedBufferID
        }
    }
}

public struct ScriptDefinition: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var isEnabled: Bool
    public var subscribedEvents: Set<ScriptEventKind>
    public var rules: [ScriptRule]
    public var source: String
    public var scope: ScriptScope
    public var allowedKeychainSecrets: Set<String>

    public init(
        id: UUID = UUID(),
        name: String,
        isEnabled: Bool,
        subscribedEvents: Set<ScriptEventKind>,
        rules: [ScriptRule],
        source: String,
        scope: ScriptScope = .global,
        allowedKeychainSecrets: Set<String> = []
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.subscribedEvents = subscribedEvents
        self.rules = rules
        self.source = source
        self.scope = scope
        self.allowedKeychainSecrets = Self.normalizedSecretNames(allowedKeychainSecrets)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case isEnabled
        case subscribedEvents
        case rules
        case source
        case scope
        case allowedKeychainSecrets
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        isEnabled = try container.decode(Bool.self, forKey: .isEnabled)
        subscribedEvents = try container.decode(Set<ScriptEventKind>.self, forKey: .subscribedEvents)
        rules = try container.decode([ScriptRule].self, forKey: .rules)
        source = try container.decode(String.self, forKey: .source)
        scope = try container.decodeIfPresent(ScriptScope.self, forKey: .scope) ?? .global
        allowedKeychainSecrets = Self.normalizedSecretNames(
            try container.decodeIfPresent(Set<String>.self, forKey: .allowedKeychainSecrets) ?? []
        )
    }

    public func allowsKeychainSecret(named name: String) -> Bool {
        Self.normalizedSecretNames([name]).first.map { allowedKeychainSecrets.contains($0) } ?? false
    }

    public static func normalizedSecretNames(_ names: some Sequence<String>) -> Set<String> {
        Set(names.compactMap { name in
            let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return normalized.isEmpty ? nil : normalized
        })
    }
}

public struct ScriptRule: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var match: ScriptMatch
    public var action: ScriptAction

    public init(id: UUID = UUID(), match: ScriptMatch, action: ScriptAction) {
        self.id = id
        self.match = match
        self.action = action
    }
}

public struct HookDefinition: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var isEnabled: Bool
    public var commandTemplate: String

    public init(id: UUID = UUID(), name: String, isEnabled: Bool, commandTemplate: String) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.commandTemplate = commandTemplate
    }
}

public struct AutomationArchive: Codable, Hashable, Sendable {
    public var scripts: [ScriptDefinition]
    public var hooks: [HookDefinition]

    public init(scripts: [ScriptDefinition] = [], hooks: [HookDefinition] = []) {
        self.scripts = scripts
        self.hooks = hooks
    }
}

public enum ScriptMatch: Codable, Hashable, Sendable {
    case contains(String)
    case prefix(String)
    case eventKind(ScriptEventKind)

    public func matches(_ event: IRCEvent) -> Bool {
        switch self {
        case .contains(let value):
            event.text.localizedCaseInsensitiveContains(value)
        case .prefix(let value):
            event.text.localizedCaseInsensitiveCompare(value) == .orderedSame || event.text.hasPrefix(value)
        case .eventKind(let kind):
            event.kind == kind
        }
    }
}

public enum ScriptAction: Codable, Hashable, Sendable {
    case drop
    case highlight
    case routeToConsole
    case runHook(String)
}

public struct ScriptPipelineDecision: Hashable, Sendable {
    public var shouldDisplay: Bool
    public var isHighlighted: Bool
    public var consoleLines: [String]
    public var hooks: [String]

    public init(
        shouldDisplay: Bool = true,
        isHighlighted: Bool = false,
        consoleLines: [String] = [],
        hooks: [String] = []
    ) {
        self.shouldDisplay = shouldDisplay
        self.isHighlighted = isHighlighted
        self.consoleLines = consoleLines
        self.hooks = hooks
    }
}

public struct ScriptEventPipeline: Sendable {
    public init() {}

    public func shouldDisplay(
        _ event: IRCEvent,
        scripts: [ScriptDefinition],
        networkID: UUID? = nil,
        bufferID: UUID? = nil
    ) -> Bool {
        evaluate(event, scripts: scripts, networkID: networkID, bufferID: bufferID).shouldDisplay
    }

    public func evaluate(
        _ event: IRCEvent,
        scripts: [ScriptDefinition],
        networkID: UUID? = nil,
        bufferID: UUID? = nil
    ) -> ScriptPipelineDecision {
        var decision = ScriptPipelineDecision()

        for script in scripts where
            script.isEnabled
            && script.scope.matches(networkID: networkID, bufferID: bufferID)
            && script.subscribedEvents.contains(event.kind)
        {
            for rule in script.rules where rule.match.matches(event) {
                switch rule.action {
                case .drop:
                    decision.shouldDisplay = false
                case .highlight:
                    decision.isHighlighted = true
                case .routeToConsole:
                    decision.consoleLines.append("[\(script.name)] \(event.text)")
                case .runHook(let hook):
                    decision.hooks.append(hook)
                }
            }
        }

        return decision
    }
}

public extension ScriptDefinition {
    static let sampleScripts: [ScriptDefinition] = [
        ScriptDefinition(
            name: "Quiet NickServ",
            isEnabled: true,
            subscribedEvents: [.notice],
            rules: [
                ScriptRule(match: .contains("This nickname is registered"), action: .drop)
            ],
            source: """
            on("notice", event => {
              if (event.sender == "NickServ") event.drop()
            })
            """
        ),
        ScriptDefinition(
            name: "Invite Console",
            isEnabled: true,
            subscribedEvents: [.invite, .serverNotice],
            rules: [
                ScriptRule(match: .eventKind(.invite), action: .routeToConsole)
            ],
            source: """
            on(["invite", "server_notice"], event => console.log(event))
            """
        )
    ]
}

public extension HookDefinition {
    static let sampleHooks: [HookDefinition] = [
        HookDefinition(
            name: "notify-build",
            isEnabled: false,
            commandTemplate: "NOTICE {sender} :Matched {kind} in {buffer}: {text}"
        )
    ]
}
