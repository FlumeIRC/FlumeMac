import Foundation
import Testing
@testable import FlumeKit

@Test
func channelFilterOnlyAppliesToItsConfiguredBuffer() {
    let networkID = UUID()
    let filteredBufferID = UUID()
    let otherBufferID = UUID()
    let filter = ScriptDefinition(
        name: "Hide joins",
        isEnabled: true,
        subscribedEvents: [.join],
        rules: [
            ScriptRule(match: .eventKind(.join), action: .drop)
        ],
        source: "",
        scope: .channel(networkID: networkID, bufferID: filteredBufferID)
    )
    let event = IRCEvent.message(
        IRCMessage(kind: .join, sender: "maria", body: "maria joined #swift", timestamp: .now)
    )
    let pipeline = ScriptEventPipeline()

    #expect(!pipeline.evaluate(
        event,
        scripts: [filter],
        networkID: networkID,
        bufferID: filteredBufferID
    ).shouldDisplay)
    #expect(pipeline.evaluate(
        event,
        scripts: [filter],
        networkID: networkID,
        bufferID: otherBufferID
    ).shouldDisplay)
}

@Test
func globalPartAndQuitFiltersApplyAcrossBuffers() {
    let filter = ScriptDefinition(
        name: "Hide departures",
        isEnabled: true,
        subscribedEvents: [.part, .quit],
        rules: [
            ScriptRule(match: .eventKind(.part), action: .drop),
            ScriptRule(match: .eventKind(.quit), action: .drop)
        ],
        source: ""
    )
    let pipeline = ScriptEventPipeline()

    for kind in [IRCMessageKind.part, .quit] {
        let event = IRCEvent.message(
            IRCMessage(kind: kind, sender: "sam", body: "departure", timestamp: .now)
        )
        #expect(!pipeline.evaluate(
            event,
            scripts: [filter],
            networkID: UUID(),
            bufferID: UUID()
        ).shouldDisplay)
    }
}

@Test
func scriptKeychainSecretAllowlistNormalizesAndDefaultsWhenDecoding() throws {
    let script = ScriptDefinition(
        name: "Service Auth",
        isEnabled: true,
        subscribedEvents: [.privmsg],
        rules: [],
        source: "",
        allowedKeychainSecrets: [" Build-Token ", "build-token", "SERVICE/API"]
    )

    #expect(script.allowedKeychainSecrets == ["build-token", "service/api"])
    #expect(script.allowsKeychainSecret(named: "BUILD-TOKEN"))
    #expect(!script.allowsKeychainSecret(named: "other-token"))

    let legacyJSON = """
    {
      "id": "00000000-0000-0000-0000-000000000777",
      "name": "Legacy",
      "isEnabled": true,
      "subscribedEvents": ["privmsg"],
      "rules": [],
      "source": "",
      "scope": { "global": {} }
    }
    """
    let legacyScript = try JSONDecoder().decode(ScriptDefinition.self, from: Data(legacyJSON.utf8))
    #expect(legacyScript.allowedKeychainSecrets.isEmpty)
}
