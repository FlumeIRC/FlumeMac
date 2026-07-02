import Foundation
import FlumeKit

struct WorkspaceSnapshot: Codable, Sendable {
    var networks: [IRCNetwork]
    var selection: BufferSelection
    var selectedThemeID: FlumeTheme.ID
    var customThemes: [CustomFlumeTheme]?
    var scripts: [ScriptDefinition]
    var hooks: [HookDefinition]?
    var notificationSettings: NotificationSettings?
    var commandAliases: [String: String]
    var layout: WorkspaceLayout?
}

struct LocalWorkspaceStore: Sendable {
    private let fileURL: URL

    init(fileManager: FileManager = .default) {
        let baseURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let directoryURL = baseURL.appendingPathComponent("FlumeMac", isDirectory: true)
        fileURL = directoryURL.appendingPathComponent("workspace.json")
    }

    func load() throws -> WorkspaceSnapshot? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return nil
        }

        let data = try Data(contentsOf: fileURL)
        var snapshot = try JSONDecoder.flume.decode(WorkspaceSnapshot.self, from: data)
        snapshot.networks = snapshot.networks.map { network in
            var network = network
            network.connectionState = .disconnected
            network.serverFeatures = IRCServerFeatures()
            network.capabilityProfile = network.serverConfiguration.map {
                IRCCapabilityProfile(requested: $0.requestedCapabilities)
            } ?? IRCCapabilityProfile()
            for bufferIndex in network.buffers.indices where network.buffers[bufferIndex].kind == .channel {
                network.buffers[bufferIndex].isJoined = false
                network.buffers[bufferIndex].members = []
            }
            return network
        }
        return snapshot
    }

    func save(_ snapshot: WorkspaceSnapshot) throws {
        let directoryURL = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)

        let data = try JSONEncoder.flume.encode(snapshot)
        try data.write(to: fileURL, options: [.atomic])
    }
}

private extension JSONEncoder {
    static var flume: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

private extension JSONDecoder {
    static var flume: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
