import Foundation
import FlumeKit
import SwiftUI
import UniformTypeIdentifiers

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

extension WorkspaceSnapshot {
    func normalizedForRuntime() -> WorkspaceSnapshot {
        var snapshot = self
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

    static func decode(from data: Data) throws -> WorkspaceSnapshot {
        try JSONDecoder.flume.decode(WorkspaceSnapshot.self, from: data)
    }

    func encodedData() throws -> Data {
        try JSONEncoder.flume.encode(self)
    }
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
        return try WorkspaceSnapshot.decode(from: data).normalizedForRuntime()
    }

    func save(_ snapshot: WorkspaceSnapshot) throws {
        let directoryURL = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)

        let data = try snapshot.encodedData()
        try data.write(to: fileURL, options: [.atomic])
    }
}

struct WorkspaceSnapshotDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    var snapshot: WorkspaceSnapshot

    init(snapshot: WorkspaceSnapshot) {
        self.snapshot = snapshot
    }

    init(configuration: ReadConfiguration) throws {
        let data = configuration.file.regularFileContents ?? Data()
        snapshot = try WorkspaceSnapshot.decode(from: data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let data = try snapshot.encodedData()
        return .init(regularFileWithContents: data)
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
