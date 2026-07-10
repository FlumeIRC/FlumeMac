import Foundation
import Testing
@testable import FlumeKit

@Test
func channelNotificationOverridesControlUnreadAndHighlights() {
    let networkID = UUID()
    let mutedBufferID = UUID()
    let allMessagesBufferID = UUID()
    let mentionsOnlyBufferID = UUID()
    let ordinaryMessage = IRCMessage(kind: .privmsg, sender: "alice", body: "hello channel", timestamp: .now)
    let mentionMessage = IRCMessage(kind: .privmsg, sender: "alice", body: "hello emilio", timestamp: .now)

    var settings = NotificationSettings(keywords: ["deploy"])
    settings.setChannelMode(.muted, networkID: networkID, bufferID: mutedBufferID)
    settings.setChannelMode(.allMessages, networkID: networkID, bufferID: allMessagesBufferID)
    settings.setChannelMode(.mentionsOnly, networkID: networkID, bufferID: mentionsOnlyBufferID)

    #expect(!settings.shouldCountUnread(networkID: networkID, bufferID: mutedBufferID))
    #expect(settings.shouldCountUnread(networkID: networkID, bufferID: allMessagesBufferID))

    #expect(!settings.shouldHighlight(
        message: mentionMessage,
        ownNickname: "emilio",
        bufferKind: .channel,
        networkID: networkID,
        bufferID: mutedBufferID
    ))
    #expect(settings.shouldHighlight(
        message: ordinaryMessage,
        ownNickname: "emilio",
        bufferKind: .channel,
        networkID: networkID,
        bufferID: allMessagesBufferID
    ))
    #expect(!settings.shouldHighlight(
        message: ordinaryMessage,
        ownNickname: "emilio",
        bufferKind: .channel,
        networkID: networkID,
        bufferID: mentionsOnlyBufferID
    ))
    #expect(settings.shouldHighlight(
        message: mentionMessage,
        ownNickname: "emilio",
        bufferKind: .channel,
        networkID: networkID,
        bufferID: mentionsOnlyBufferID
    ))
}

@Test
func channelNotificationOverridesDecodeFromLegacySettings() throws {
    let legacyJSON = """
    {
      "isEnabled": true,
      "highlightsMentions": true,
      "highlightsDirectMessages": true,
      "keywords": ["deploy"],
      "mutedSenders": ["bot"]
    }
    """

    let settings = try JSONDecoder().decode(NotificationSettings.self, from: Data(legacyJSON.utf8))

    #expect(settings.channelOverrides.isEmpty)
    #expect(settings.keywords == ["deploy"])
    #expect(settings.mutedSenders == ["bot"])
}
