import Foundation

struct WorkspaceLayout: Codable, Equatable, Sendable {
    var presentation: WorkspacePresentation
    var networkPaneMode: NetworkPaneMode
    var showsBuffers: Bool
    var showsMembers: Bool
    var networkColumnWidth: Double
    var bufferColumnWidth: Double
    var memberColumnWidth: Double
    var detachedBuffers: [DetachedBuffer]

    static let `default` = WorkspaceLayout(
        presentation: .expanded,
        networkPaneMode: .visible,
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
        case networkPaneMode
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
        networkPaneMode: NetworkPaneMode,
        showsBuffers: Bool,
        showsMembers: Bool,
        networkColumnWidth: Double,
        bufferColumnWidth: Double,
        memberColumnWidth: Double,
        detachedBuffers: [DetachedBuffer]
    ) {
        self.presentation = presentation
        self.networkPaneMode = networkPaneMode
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
        networkPaneMode = try container.decodeIfPresent(NetworkPaneMode.self, forKey: .networkPaneMode)
            ?? ((try container.decodeIfPresent(Bool.self, forKey: .showsNetworks) ?? true) ? .visible : .hidden)
        showsBuffers = try container.decodeIfPresent(Bool.self, forKey: .showsBuffers) ?? true
        showsMembers = try container.decodeIfPresent(Bool.self, forKey: .showsMembers) ?? true
        networkColumnWidth = try container.decodeIfPresent(Double.self, forKey: .networkColumnWidth) ?? 220
        bufferColumnWidth = try container.decodeIfPresent(Double.self, forKey: .bufferColumnWidth) ?? 230
        memberColumnWidth = try container.decodeIfPresent(Double.self, forKey: .memberColumnWidth) ?? 190
        detachedBuffers = try container.decodeIfPresent([DetachedBuffer].self, forKey: .detachedBuffers) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(presentation, forKey: .presentation)
        try container.encode(networkPaneMode, forKey: .networkPaneMode)
        try container.encode(networkPaneMode == .visible, forKey: .showsNetworks)
        try container.encode(showsBuffers, forKey: .showsBuffers)
        try container.encode(showsMembers, forKey: .showsMembers)
        try container.encode(networkColumnWidth, forKey: .networkColumnWidth)
        try container.encode(bufferColumnWidth, forKey: .bufferColumnWidth)
        try container.encode(memberColumnWidth, forKey: .memberColumnWidth)
        try container.encode(detachedBuffers, forKey: .detachedBuffers)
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

enum NetworkPaneMode: String, CaseIterable, Codable, Sendable {
    case visible
    case hidden
    case autoHide

    var title: String {
        switch self {
        case .visible:
            "Always Visible"
        case .hidden:
            "Hidden"
        case .autoHide:
            "Auto-Hide"
        }
    }
}
