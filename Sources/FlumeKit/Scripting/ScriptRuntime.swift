import Foundation

public struct ScriptEventContext: Codable, Hashable, Sendable {
    public var eventKind: ScriptEventKind
    public var networkName: String
    public var bufferName: String?
    public var sender: String
    public var body: String
    public var timestamp: Date

    public init(
        eventKind: ScriptEventKind,
        networkName: String,
        bufferName: String?,
        sender: String,
        body: String,
        timestamp: Date
    ) {
        self.eventKind = eventKind
        self.networkName = networkName
        self.bufferName = bufferName
        self.sender = sender
        self.body = body
        self.timestamp = timestamp
    }
}

public struct ScriptRuntimeDecision: Codable, Hashable, Sendable {
    public var shouldDisplay: Bool
    public var highlights: [String]
    public var consoleLines: [String]
    public var outboundCommands: [String]

    public init(
        shouldDisplay: Bool = true,
        highlights: [String] = [],
        consoleLines: [String] = [],
        outboundCommands: [String] = []
    ) {
        self.shouldDisplay = shouldDisplay
        self.highlights = highlights
        self.consoleLines = consoleLines
        self.outboundCommands = outboundCommands
    }
}

public protocol ScriptRuntime: Sendable {
    func evaluate(_ event: ScriptEventContext, scripts: [ScriptDefinition]) async -> ScriptRuntimeDecision
}

public protocol ScriptSecretProvider: Sendable {
    func secret(named name: String, for script: ScriptDefinition) async -> String?
}

public struct PlannedJavaScriptRuntime: ScriptRuntime {
    public init() {}

    public func evaluate(_ event: ScriptEventContext, scripts: [ScriptDefinition]) async -> ScriptRuntimeDecision {
        // JavaScriptCore execution will live behind this boundary. The current rule
        // pipeline remains active until sandbox permissions and script APIs are wired.
        ScriptRuntimeDecision()
    }
}
