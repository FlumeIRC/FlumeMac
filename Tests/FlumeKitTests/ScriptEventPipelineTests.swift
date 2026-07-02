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
