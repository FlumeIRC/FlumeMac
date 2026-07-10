import Foundation
import JavaScriptCore

public struct JavaScriptCoreScriptRuntime: ScriptRuntime {
    public static let maximumOutboundCommandsPerScript = 8
    public static let defaultExecutionTimeout: TimeInterval = 0.1

    private let secretProvider: (any ScriptSecretProvider)?
    private let executionTimeout: TimeInterval

    public init(
        secretProvider: (any ScriptSecretProvider)? = nil,
        executionTimeout: TimeInterval = Self.defaultExecutionTimeout
    ) {
        self.secretProvider = secretProvider
        self.executionTimeout = executionTimeout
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

        let workItem = DispatchWorkItem {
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
        }

        DispatchQueue.global(qos: .userInitiated).async(execute: workItem)
        if workItem.wait(timeout: .now() + executionTimeout) == .timedOut {
            state.markTimedOut(after: executionTimeout)
        }

        let snapshot = state.snapshot()
        return ScriptRuntimeDecision(
            shouldDisplay: !snapshot.didDrop,
            highlights: snapshot.didHighlight ? [script.name] : [],
            consoleLines: snapshot.consoleLines,
            outboundCommands: Array(snapshot.outboundCommands.prefix(Self.maximumOutboundCommandsPerScript))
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
        state.drop()
    }

    func highlight() {
        state.highlight()
    }

    func command(_ rawCommand: String) {
        let command = rawCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty else {
            return
        }
        guard state.appendOutboundCommand(command) else {
            return
        }
    }

    func reply(_ text: String) {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, !sender.isEmpty, sender != "server" else {
            return
        }
        guard state.appendOutboundCommand("PRIVMSG \(sender) :\(body)") else {
            return
        }
    }
}

private final class ScriptRuntimeState {
    let scriptName: String
    private let lock = NSLock()
    private var didDrop = false
    private var didHighlight = false
    private var consoleLines: [String] = []
    private var outboundCommands: [String] = []
    private var didLogOutboundLimit = false
    private var didTimeout = false

    init(scriptName: String) {
        self.scriptName = scriptName
    }

    func drop() {
        lock.withLock {
            guard !didTimeout else {
                return
            }
            didDrop = true
        }
    }

    func highlight() {
        lock.withLock {
            guard !didTimeout else {
                return
            }
            didHighlight = true
        }
    }

    func appendOutboundCommand(_ command: String) -> Bool {
        lock.withLock {
            guard !didTimeout else {
                return false
            }
            if outboundCommands.count < JavaScriptCoreScriptRuntime.maximumOutboundCommandsPerScript {
                outboundCommands.append(command)
                return true
            }
            if !didLogOutboundLimit {
                didLogOutboundLimit = true
                consoleLines.append("[\(scriptName)] Outbound command limit reached; additional commands were ignored.")
            }
            return false
        }
    }

    func log(_ line: String) {
        lock.withLock {
            guard !didTimeout else {
                return
            }
            consoleLines.append("[\(scriptName)] \(line)")
        }
    }

    func markTimedOut(after seconds: TimeInterval) {
        lock.withLock {
            guard !didTimeout else {
                return
            }
            didTimeout = true
            consoleLines.append("[\(scriptName)] Script timed out after \(Self.formatTimeout(seconds)) seconds.")
        }
    }

    func snapshot() -> (didDrop: Bool, didHighlight: Bool, consoleLines: [String], outboundCommands: [String]) {
        lock.withLock {
            (didDrop, didHighlight, consoleLines, outboundCommands)
        }
    }
    private static func formatTimeout(_ seconds: TimeInterval) -> String {
        let rounded = (seconds * 1000).rounded(.toNearestOrAwayFromZero) / 1000
        return String(format: "%.3f", rounded)
    }
}

private extension NSLock {
    func withLock<T>(_ body: () -> T) -> T {
        lock()
        defer { unlock() }
        return body()
    }
}
