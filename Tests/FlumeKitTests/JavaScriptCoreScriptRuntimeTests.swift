import Foundation
import Testing
@testable import FlumeKit

private struct TestSecretProvider: ScriptSecretProvider {
    var secrets: [String: String]

    func secret(named name: String, for script: ScriptDefinition) -> String? {
        guard script.allowsKeychainSecret(named: name) else {
            return nil
        }
        return secrets[name.lowercased()]
    }
}

private func context(kind: ScriptEventKind = .privmsg, body: String = "hello") -> ScriptEventContext {
    ScriptEventContext(
        eventKind: kind,
        networkName: "TestNet",
        bufferName: "#swift",
        sender: "alice",
        body: body,
        timestamp: Date(timeIntervalSince1970: 1_700_000_000)
    )
}

@Test
func javaScriptRuntimeDropsHighlightsLogsAndSendsCommands() {
    let script = ScriptDefinition(
        name: "moderator",
        isEnabled: true,
        subscribedEvents: [.privmsg],
        rules: [],
        source: """
        on("privmsg", event => {
          console.log(event.network + "/" + event.buffer + ": " + event.text)
          event.highlight()
          event.command("NOTICE " + event.sender + " :checked")
          if (event.text.indexOf("secret") >= 0) event.drop()
        })
        """
    )
    let runtime = JavaScriptCoreScriptRuntime()
    let decision = runtime.evaluateSync(context(body: "this is secret"), scripts: [script])

    #expect(!decision.shouldDisplay)
    #expect(decision.highlights == ["moderator"])
    #expect(decision.consoleLines == ["[moderator] TestNet/#swift: this is secret"])
    #expect(decision.outboundCommands == ["NOTICE alice :checked"])
}

@Test
func javaScriptRuntimeReadsOnlyAllowedKeychainSecrets() {
    let script = ScriptDefinition(
        name: "auth",
        isEnabled: true,
        subscribedEvents: [.privmsg],
        rules: [],
        source: """
        on(["privmsg"], event => {
          console.log("token=" + keychain.get("api-token"))
          console.log("denied=" + keychain.get("other-token"))
          event.reply("ok")
        })
        """,
        allowedKeychainSecrets: ["api-token"]
    )
    let runtime = JavaScriptCoreScriptRuntime(
        secretProvider: TestSecretProvider(secrets: ["api-token": "abc123", "other-token": "nope"])
    )
    let decision = runtime.evaluateSync(context(), scripts: [script])

    #expect(decision.consoleLines.contains("[auth] token=abc123"))
    #expect(decision.consoleLines.contains("[auth] Denied keychain.get(\"other-token\"): not in script allowlist."))
    #expect(decision.consoleLines.contains("[auth] denied=undefined"))
    #expect(decision.outboundCommands == ["PRIVMSG alice :ok"])
}

@Test
func javaScriptRuntimeReportsExceptionsAsConsoleLines() {
    let script = ScriptDefinition(
        name: "broken",
        isEnabled: true,
        subscribedEvents: [.privmsg],
        rules: [],
        source: """
        on("privmsg", event => {
          throw new Error("boom")
        })
        """
    )
    let decision = JavaScriptCoreScriptRuntime().evaluateSync(context(), scripts: [script])

    #expect(decision.shouldDisplay)
    #expect(decision.consoleLines.contains { $0.contains("[broken] Exception: Error: boom") })
}

@Test
func javaScriptRuntimeCapsOutboundCommandsPerScript() {
    let script = ScriptDefinition(
        name: "noisy",
        isEnabled: true,
        subscribedEvents: [.privmsg],
        rules: [],
        source: """
        on("privmsg", event => {
          for (let i = 0; i < 20; i++) {
            event.command("NOTICE " + event.sender + " :" + i)
          }
        })
        """
    )
    let decision = JavaScriptCoreScriptRuntime().evaluateSync(context(), scripts: [script])

    #expect(decision.outboundCommands.count == JavaScriptCoreScriptRuntime.maximumOutboundCommandsPerScript)
    #expect(decision.outboundCommands.first == "NOTICE alice :0")
    #expect(decision.outboundCommands.last == "NOTICE alice :7")
    #expect(decision.consoleLines == ["[noisy] Outbound command limit reached; additional commands were ignored."])
}

@Test
func javaScriptRuntimeStopsReportingAfterTimeout() {
    let script = ScriptDefinition(
        name: "slow",
        isEnabled: true,
        subscribedEvents: [.privmsg],
        rules: [],
        source: """
        on("privmsg", event => {
          const start = Date.now()
          while (Date.now() - start < 100) {}
          console.log("too late")
          event.command("NOTICE " + event.sender + " :late")
        })
        """
    )
    let runtime = JavaScriptCoreScriptRuntime(executionTimeout: 0.01)
    let decision = runtime.evaluateSync(context(), scripts: [script])

    #expect(decision.shouldDisplay)
    #expect(decision.consoleLines.contains { $0.contains("Script timed out after 0.010 seconds.") })
    #expect(!decision.consoleLines.contains { $0.contains("too late") })
    #expect(decision.outboundCommands.isEmpty)
}

@Test
func automationArchiveRoundTripsScriptsAndHooks() throws {
    let archive = AutomationArchive(
        scripts: [
            ScriptDefinition(
                name: "archive",
                isEnabled: true,
                subscribedEvents: [.privmsg],
                rules: [ScriptRule(match: .contains("hi"), action: .highlight)],
                source: "on('privmsg', event => event.highlight())",
                allowedKeychainSecrets: ["api-token"]
            )
        ],
        hooks: [
            HookDefinition(name: "notify", isEnabled: false, commandTemplate: "NOTICE {sender} :matched")
        ]
    )

    let data = try JSONEncoder().encode(archive)
    let decoded = try JSONDecoder().decode(AutomationArchive.self, from: data)

    #expect(decoded == archive)
}
