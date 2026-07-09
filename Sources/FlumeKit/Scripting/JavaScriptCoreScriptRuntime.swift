import Foundation
import JavaScriptCore

public struct JavaScriptCoreScriptRuntime: ScriptRuntime {
    public static let maximumOutboundCommandsPerScript = 8

    private let secretProvider: (any ScriptSecretProvider)?

    public init(secretProvider: (any ScriptSecretProvider)? = nil) {
        self.secretProvider = secretProvider
    }

    public func evaluate(_ event: ScriptEventContext, scripts: [ScriptDefinition]) async -> ScriptRuntimeDecision {
        evaluateSync(event, scripts: scripts)
    }

    public func evaluateSync(_ event: ScriptEventContext, scripts: [ScriptDefinition]) -> ScriptRuntimeDecision {
        var combined = ScriptRuntimeDecision()

        for script in scripts where script.isEnabled
            && script.subscribedEvents.contains(event.eventKind)
            && !script.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            let result = evaluate(script, event: event)
            combined.shouldDisplay = combined.shouldDisplay && result.shouldDisplay
            combined.highlights.append(contentsOf: result.highlights)
            combined.consoleLines.append(contentsOf: result.consoleLines)
            combined.outboundCommands.append(contentsOf: result.outboundCommands)
        }

        return combined
    }

    private func evaluate(_ script: ScriptDefinition, event: ScriptEventContext) -> ScriptRuntimeDecision {
        let state = ScriptRuntimeState(scriptName: script.name)
        guard let context = JSContext() else {
            return ScriptRuntimeDecision(consoleLines: ["[\(script.name)] JavaScriptCore context unavailable."])
        }

        context.exceptionHandler = { _, exception in
            state.log("Exception: \(exception?.toString() ?? "unknown JavaScript error")")
        }

        installConsole(in: context, state: state)
        installKeychain(in: context, script: script, state: state)

        let eventObject = ScriptEventObject(context: event, state: state)
        context.setObject(eventObject, forKeyedSubscript: "__flumeEvent" as NSString)

        let onBlock: @convention(block) (JSValue, JSValue) -> Void = { eventNames, handler in
            guard handler.isObject else {
                state.log("on(...) ignored because handler is not a function.")
                return
            }
            guard matches(event.eventKind.rawValue, eventNames: eventNames) else {
                return
            }
            handler.call(withArguments: [eventObject])
        }
        context.setObject(onBlock, forKeyedSubscript: "on" as NSString)

        context.evaluateScript(script.source, withSourceURL: URL(fileURLWithPath: "\(script.name).js"))

        return ScriptRuntimeDecision(
            shouldDisplay: !state.didDrop,
            highlights: state.didHighlight ? [script.name] : [],
            consoleLines: state.consoleLines,
            outboundCommands: Array(state.outboundCommands.prefix(Self.maximumOutboundCommandsPerScript))
        )
    }

    private func installConsole(in context: JSContext, state: ScriptRuntimeState) {
        let console = JSValue(newObjectIn: context)
        let logBlock: @convention(block) (JSValue) -> Void = { value in
            state.log(value.toString() ?? "\(value)")
        }
        console?.setObject(logBlock, forKeyedSubscript: "log" as NSString)
        context.setObject(console, forKeyedSubscript: "console" as NSString)
    }

    private func installKeychain(in context: JSContext, script: ScriptDefinition, state: ScriptRuntimeState) {
        let keychain = JSValue(newObjectIn: context)
        let getBlock: @convention(block) (String) -> String? = { name in
            guard script.allowsKeychainSecret(named: name) else {
                state.log("Denied keychain.get(\"\(name)\"): not in script allowlist.")
                return nil
            }
            return secretProvider?.secret(named: name, for: script)
        }
        keychain?.setObject(getBlock, forKeyedSubscript: "get" as NSString)
        context.setObject(keychain, forKeyedSubscript: "keychain" as NSString)
    }
}

private func matches(_ eventKind: String, eventNames: JSValue) -> Bool {
    if eventNames.isString {
        return eventNames.toString() == eventKind
    }

    if eventNames.isArray, let values = eventNames.toArray() {
        return values.contains { value in
            (value as? String) == eventKind
        }
    }

    return false
}

@objc private protocol ScriptEventObjectExport: JSExport {
    var kind: String { get }
    var network: String { get }
    var buffer: String? { get }
    var sender: String { get }
    var text: String { get }
    var timestamp: String { get }

    func drop()
    func highlight()
    func command(_ rawCommand: String)
    func reply(_ text: String)
}

private final class ScriptEventObject: NSObject, ScriptEventObjectExport {
    let kind: String
    let network: String
    let buffer: String?
    let sender: String
    let text: String
    let timestamp: String

    private let state: ScriptRuntimeState

    init(context: ScriptEventContext, state: ScriptRuntimeState) {
        kind = context.eventKind.rawValue
        network = context.networkName
        buffer = context.bufferName
        sender = context.sender
        text = context.body
        timestamp = ISO8601DateFormatter().string(from: context.timestamp)
        self.state = state
    }

    func drop() {
        state.didDrop = true
    }

    func highlight() {
        state.didHighlight = true
    }

    func command(_ rawCommand: String) {
        let command = rawCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty else {
            return
        }
        guard state.canAppendOutboundCommand else {
            return
        }
        state.outboundCommands.append(command)
    }

    func reply(_ text: String) {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, !sender.isEmpty, sender != "server" else {
            return
        }
        guard state.canAppendOutboundCommand else {
            return
        }
        state.outboundCommands.append("PRIVMSG \(sender) :\(body)")
    }
}

private final class ScriptRuntimeState {
    let scriptName: String
    var didDrop = false
    var didHighlight = false
    var consoleLines: [String] = []
    var outboundCommands: [String] = []
    private var didLogOutboundLimit = false

    init(scriptName: String) {
        self.scriptName = scriptName
    }

    var canAppendOutboundCommand: Bool {
        if outboundCommands.count < JavaScriptCoreScriptRuntime.maximumOutboundCommandsPerScript {
            return true
        }
        if !didLogOutboundLimit {
            didLogOutboundLimit = true
            log("Outbound command limit reached; additional commands were ignored.")
        }
        return false
    }

    func log(_ line: String) {
        consoleLines.append("[\(scriptName)] \(line)")
    }
}
