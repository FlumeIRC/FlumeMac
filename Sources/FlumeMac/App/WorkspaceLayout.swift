import Foundation

struct WorkspaceLayout: Codable, Equatable, Sendable {
    var presentation: WorkspacePresentation
    var showsNetworks: Bool
    var showsBuffers: Bool
    var showsMembers: Bool
    var networkColumnWidth: Double
    var bufferColumnWidth: Double
    var memberColumnWidth: Double
    var detachedBuffers: [DetachedBuffer]

    static let `default` = WorkspaceLayout(
        presentation: .expanded,
        showsNetworks: true,
        showsBuffers: true,
        showsMembers: true,
        networkColumnWidth: 220,
        bufferColumnWidth: 230,
        memberColumnWidth: 190,
        detachedBuffers: []
    )

    mutating func reset() {
        self = .default
    }

    private enum CodingKeys: String, CodingKey {
        case presentation
        case showsNetworks
        case showsBuffers
        case showsMembers
        case networkColumnWidth
        case bufferColumnWidth
        case memberColumnWidth
        case detachedBuffers
    }

    init(
        presentation: WorkspacePresentation,
        showsNetworks: Bool,
        showsBuffers: Bool,
        showsMembers: Bool,
        networkColumnWidth: Double,
        bufferColumnWidth: Double,
        memberColumnWidth: Double,
        detachedBuffers: [DetachedBuffer]
    ) {
        self.presentation = presentation
        self.showsNetworks = showsNetworks
        self.showsBuffers = showsBuffers
        self.showsMembers = showsMembers
        self.networkColumnWidth = networkColumnWidth
        self.bufferColumnWidth = bufferColumnWidth
        self.memberColumnWidth = memberColumnWidth
        self.detachedBuffers = detachedBuffers
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        presentation = try container.decodeIfPresent(WorkspacePresentation.self, forKey: .presentation) ?? .expanded
        showsNetworks = try container.decodeIfPresent(Bool.self, forKey: .showsNetworks) ?? true
        showsBuffers = try container.decodeIfPresent(Bool.self, forKey: .showsBuffers) ?? true
        showsMembers = try container.decodeIfPresent(Bool.self, forKey: .showsMembers) ?? true
        networkColumnWidth = try container.decodeIfPresent(Double.self, forKey: .networkColumnWidth) ?? 220
        bufferColumnWidth = try container.decodeIfPresent(Double.self, forKey: .bufferColumnWidth) ?? 230
        memberColumnWidth = try container.decodeIfPresent(Double.self, forKey: .memberColumnWidth) ?? 190
        detachedBuffers = try container.decodeIfPresent([DetachedBuffer].self, forKey: .detachedBuffers) ?? []
    }
}

struct DetachedBuffer: Identifiable, Codable, Hashable, Sendable {
    var networkID: UUID
    var bufferID: UUID

    var id: String {
        "\(networkID.uuidString):\(bufferID.uuidString)"
    }
}

enum WorkspacePresentation: String, CaseIterable, Codable, Sendable {
    case expanded
    case compact
    case focus

    var title: String {
        switch self {
        case .expanded:
            "Expanded"
        case .compact:
            "Compact"
        case .focus:
            "Focus"
        }
    }
}
