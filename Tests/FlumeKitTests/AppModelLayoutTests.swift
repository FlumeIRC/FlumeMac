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
