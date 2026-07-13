import Foundation
import Testing
import FlumeKit
@testable import FlumeMac

@MainActor
private func makeLayoutModel(layout: WorkspaceLayout = .default) -> (model: AppModel, networkID: IRCNetwork.ID, statusID: IRCBuffer.ID, channelID: IRCBuffer.ID) {
    let networkID = UUID(uuidString: "00000000-0000-0000-0000-000000000303")!
    let statusID = UUID(uuidString: "00000000-0000-0000-0000-000000000404")!
    let channelID = UUID(uuidString: "00000000-0000-0000-0000-000000000505")!
    let network = IRCNetwork(
        id: networkID,
        name: "Layout",
        serverAddress: "irc.layout.test",
        serverConfiguration: IRCServerConfiguration(host: "irc.layout.test", nickname: "me"),
        connectionState: .disconnected,
        buffers: [
            IRCBuffer(id: statusID, kind: .status, name: "Status", topic: "", messages: [], members: []),
            IRCBuffer(id: channelID, kind: .channel, name: "#layout", topic: "", messages: [], members: [])
        ]
    )
    let model = AppModel(
        networks: [network],
        selection: BufferSelection(networkID: networkID, bufferID: statusID),
        workspaceLayout: layout,
        enableWorkspacePersistence: false
    )
    return (model, networkID, statusID, channelID)
}

@Test
@MainActor
func appModelPrunesInvalidDetachedBuffersOnInitialization() {
    let validNetworkID = UUID(uuidString: "00000000-0000-0000-0000-000000000303")!
    let validBufferID = UUID(uuidString: "00000000-0000-0000-0000-000000000505")!
    let missingNetworkID = UUID(uuidString: "00000000-0000-0000-0000-000000000606")!
    let missingBufferID = UUID(uuidString: "00000000-0000-0000-0000-000000000707")!
    var layout = WorkspaceLayout.default
    let valid = DetachedBuffer(networkID: validNetworkID, bufferID: validBufferID)
    let invalid = DetachedBuffer(networkID: missingNetworkID, bufferID: missingBufferID)
    layout.detachedBuffers = [valid, invalid]

    let fixture = makeLayoutModel(layout: layout)

    #expect(fixture.model.detachedBuffers == [valid])
}

@Test
@MainActor
func appModelRestoresDetachedBufferScenesIntoWorkspaceLayout() {
    let fixture = makeLayoutModel()
    let detached = DetachedBuffer(networkID: fixture.networkID, bufferID: fixture.channelID)

    fixture.model.restoreDetachedBufferScene(detached)
    fixture.model.restoreDetachedBufferScene(detached)

    #expect(fixture.model.detachedBuffers == [detached])
}

@Test
@MainActor
func appModelIgnoresRestoredDetachedScenesForMissingBuffers() {
    let fixture = makeLayoutModel()
    let missing = DetachedBuffer(
        networkID: fixture.networkID,
        bufferID: UUID(uuidString: "00000000-0000-0000-0000-000000000808")!
    )

    fixture.model.restoreDetachedBufferScene(missing)

    #expect(fixture.model.detachedBuffers.isEmpty)
}

@Test
@MainActor
func workspaceSnapshotNormalizesRuntimeStateForImportAndPersistence() {
    let networkID = UUID(uuidString: "00000000-0000-0000-0000-000000001111")!
    let bufferID = UUID(uuidString: "00000000-0000-0000-0000-000000002222")!
    let configuration = IRCServerConfiguration(
        host: "irc.example.test",
        nickname: "me",
        requestedCapabilities: ["server-time", "message-tags", "draft/unsupported"]
    )
    let snapshot = WorkspaceSnapshot(
        networks: [
            IRCNetwork(
                id: networkID,
                name: "Example",
                serverAddress: "irc.example.test:6697",
                serverConfiguration: configuration,
                capabilityProfile: IRCCapabilityProfile(requested: ["draft/unsupported"]),
                serverFeatures: IRCServerFeatures(tokens: ["echo-message": nil]),
                connectionState: .connected,
                buffers: [
                    IRCBuffer(
                        id: bufferID,
                        kind: .channel,
                        name: "#swift",
                        topic: "Topic",
                        messages: [IRCMessage(kind: .privmsg, sender: "sam", body: "hello", timestamp: .now)],
                        members: [ChannelMember(nick: "sam", mode: .normal)],
                        unreadCount: 1,
                        isJoined: true
                    )
                ],
                unreadCount: 1
            )
        ],
        selection: BufferSelection(networkID: networkID, bufferID: bufferID),
        selectedThemeID: FlumeTheme.presets[0].id,
        customThemes: [],
        scripts: [],
        hooks: [],
        notificationSettings: NotificationSettings(),
        commandAliases: [:],
        layout: .default
    )

    let normalized = snapshot.normalizedForRuntime()
    let normalizedNetwork = normalized.networks[0]
    let normalizedBuffer = normalizedNetwork.buffers[0]

    #expect(normalizedNetwork.connectionState == .disconnected)
    #expect(normalizedNetwork.serverFeatures == IRCServerFeatures())
    #expect(normalizedNetwork.capabilityProfile.requested == configuration.requestedCapabilities)
    #expect(normalizedBuffer.isJoined == false)
    #expect(normalizedBuffer.members.isEmpty)
    #expect(normalizedBuffer.messages == snapshot.networks[0].buffers[0].messages)
}

@Test
@MainActor
func appModelClearsScrollbackAcrossNetworksAndBuffers() {
    let fixture = makeLayoutModel()
    fixture.model.networks[0].buffers[0].messages = [
        IRCMessage(kind: .privmsg, sender: "sam", body: "one", timestamp: .now)
    ]
    fixture.model.networks[0].buffers[0].unreadCount = 2
    fixture.model.networks[0].buffers[1].messages = [
        IRCMessage(kind: .notice, sender: "maria", body: "two", timestamp: .now)
    ]
    fixture.model.networks[0].buffers[1].unreadCount = 1
    fixture.model.networks[0].unreadCount = 3

    fixture.model.clearScrollback()

    #expect(fixture.model.networks[0].buffers.allSatisfy { $0.messages.isEmpty })
    #expect(fixture.model.networks[0].buffers.allSatisfy { $0.unreadCount == 0 })
    #expect(fixture.model.networks[0].unreadCount == 0)
}

@Test
@MainActor
func serverSettingsDraftSwitchesAndStoresIdentityProfiles() {
    let firstID = UUID(uuidString: "00000000-0000-0000-0000-00000000A001")!
    let secondID = UUID(uuidString: "00000000-0000-0000-0000-00000000A002")!
    let network = IRCNetwork(
        name: "Profiles",
        serverAddress: "irc.profiles.test:6697",
        serverConfiguration: IRCServerConfiguration(
            host: "irc.profiles.test",
            nickname: "work",
            username: "work-user",
            realName: "Work User",
            identityProfiles: [
                IRCIdentityProfile(id: firstID, name: "Work", nickname: "work", username: "work-user", realName: "Work User"),
                IRCIdentityProfile(id: secondID, name: "Personal", nickname: "home", username: "home-user", realName: "Home User", saslUsername: "home-account")
            ],
            selectedIdentityProfileID: firstID
        ),
        connectionState: .disconnected,
        buffers: [IRCBuffer(kind: .status, name: "Status", topic: "", messages: [], members: [])]
    )
    var draft = ServerSettingsDraft(network: network)

    draft.selectIdentityProfile(secondID)
    draft.realName = "Updated Home"
    draft.upsertCurrentIdentityProfile()

    #expect(draft.nickname == "home")
    #expect(draft.username == "home-user")
    #expect(draft.saslUsername == "home-account")
    #expect(draft.identityProfiles.first { $0.id == secondID }?.realName == "Updated Home")
}
