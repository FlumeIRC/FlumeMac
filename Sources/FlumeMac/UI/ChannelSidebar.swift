import FlumeKit
import SwiftUI

struct ChannelSidebar: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.flumeTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.selectedNetwork?.name ?? "No Network")
                        .font(.system(size: 14, weight: .semibold))
                    Text(model.selectedNetwork?.connectionState.rawValue ?? "Disconnected")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 8) {
                    if shouldOfferNetworkPaneRestore {
                        NetworkPaneRecoveryMenu(
                            mode: model.workspaceLayout.networkPaneMode,
                            showNetworkPane: showNetworkPane,
                            useAutoHide: useAutoHideNetworkPane,
                            resetLayout: model.resetWorkspaceLayout
                        )
                    }

                    Button {
                        model.presentChannelList()
                    } label: {
                        Image(systemName: "list.bullet.rectangle")
                    }
                    .buttonStyle(.borderless)
                    .help("Channel list")

                    Button {
                        toggleConnection()
                    } label: {
                        Image(systemName: model.selectedNetwork?.connectionState == .connected ? "stop.fill" : "play.fill")
                    }
                    .buttonStyle(.borderless)
                    .help(model.selectedNetwork?.connectionState == .connected ? "Disconnect" : "Connect")

                    Button {
                        model.presentServerSettings(for: model.selectedNetwork)
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                    .buttonStyle(.borderless)
                    .help("Server settings")
                }
                .foregroundStyle(theme.accent)
            }
            .padding(.horizontal, 14)
            .padding(.top, 18)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if let network = model.selectedNetwork {
                        SectionLabel("Buffers")
                        ForEach(network.buffers) { buffer in
                            Button {
                                model.select(buffer: buffer, in: network)
                            } label: {
                                ChannelRow(
                                    buffer: buffer,
                                    isSelected: model.selection.bufferID == buffer.id
                                )
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button {
                                    model.detachBuffer(networkID: network.id, bufferID: buffer.id)
                                } label: {
                                    Label("Open in Window", systemImage: "macwindow.badge.plus")
                                }

                                if buffer.kind == .channel {
                                    Divider()

                                    Button(role: .destructive) {
                                        model.leaveChannel(networkID: network.id, bufferID: buffer.id)
                                    } label: {
                                        Label("Leave Channel", systemImage: "rectangle.portrait.and.arrow.right")
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
            }

            Button {
                model.presentScriptEditor()
            } label: {
                ScriptStatusPanel(scripts: model.scripts)
            }
            .buttonStyle(.plain)
            .help("Edit filters and hooks")
                .padding([.horizontal, .bottom], 12)

            if let profile = model.selectedNetwork?.capabilityProfile {
                CapabilityStatusPanel(profile: profile)
                    .padding([.horizontal, .bottom], 12)
            }
        }
    }

    private func toggleConnection() {
        if model.selectedNetwork?.connectionState == .connected {
            model.disconnectSelectedNetwork()
        } else {
            model.connectSelectedNetwork()
        }
    }

    private var shouldOfferNetworkPaneRestore: Bool {
        model.workspaceLayout.networkPaneMode != .visible
            || model.workspaceLayout.presentation == .focus
    }

    private func showNetworkPane() {
        model.workspaceLayout.networkPaneMode = .visible
        if model.workspaceLayout.presentation == .focus {
            model.workspaceLayout.presentation = .expanded
        }
    }

    private func useAutoHideNetworkPane() {
        model.workspaceLayout.networkPaneMode = .autoHide
        if model.workspaceLayout.presentation == .focus {
            model.workspaceLayout.presentation = .expanded
        }
    }
}

private struct NetworkPaneRecoveryMenu: View {
    var mode: NetworkPaneMode
    var showNetworkPane: () -> Void
    var useAutoHide: () -> Void
    var resetLayout: () -> Void
    @Environment(\.flumeTheme) private var theme

    var body: some View {
        Menu {
            Button {
                showNetworkPane()
            } label: {
                Label("Show Network Pane", systemImage: "sidebar.left")
            }

            Button {
                useAutoHide()
            } label: {
                Label("Auto-Hide Network Pane", systemImage: "sidebar.left")
            }

            Divider()

            Button {
                resetLayout()
            } label: {
                Label("Reset Layout", systemImage: "arrow.counterclockwise")
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 11, weight: .semibold))
                Text(mode == .autoHide ? "Auto" : "Networks")
                    .font(.system(size: 11, weight: .semibold))
            }
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background {
                Capsule()
                    .fill(theme.accent.opacity(0.14))
                    .overlay {
                        Capsule()
                            .stroke(theme.accent.opacity(0.28), lineWidth: 1)
                    }
            }
        }
        .menuStyle(.borderlessButton)
        .accessibilityLabel("Network Pane Options")
        .help("Network pane")
    }
}

private struct ChannelRow: View {
    var buffer: IRCBuffer
    var isSelected: Bool
    @Environment(\.flumeTheme) private var theme

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: buffer.systemImageName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isSelected ? theme.accent : .secondary)

            Text(buffer.name)
                .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                .lineLimit(1)

            Spacer(minLength: 6)

            if buffer.unreadCount > 0 {
                UnreadBadge(count: buffer.unreadCount)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background {
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? theme.accent.opacity(0.20) : .clear)
        }
    }
}

private struct ScriptStatusPanel: View {
    var scripts: [ScriptDefinition]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "curlybraces")
                Text("Scripts")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("\(scripts.filter(\.isEnabled).count)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            ForEach(scripts.prefix(2)) { script in
                HStack(spacing: 7) {
                    Circle()
                        .fill(script.isEnabled ? .green : .secondary)
                        .frame(width: 6, height: 6)
                    Text(script.name)
                        .font(.system(size: 11))
                        .lineLimit(1)
                }
            }
        }
        .padding(10)
        .background(.black.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct CapabilityStatusPanel: View {
    var profile: IRCCapabilityProfile

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "checklist.checked")
                Text("IRCv3")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("\(profile.acknowledged.count)/\(profile.requested.count)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            if profile.acknowledged.isEmpty {
                Text("Waiting for capability negotiation")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            } else {
                Text(profile.acknowledged.sorted().prefix(4).joined(separator: ", "))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            if !profile.rejected.isEmpty {
                Text("Rejected: \(profile.rejected.sorted().prefix(3).joined(separator: ", "))")
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
            }
        }
        .padding(10)
        .background(.black.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
    }
}

struct SectionLabel: View {
    var title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
    }
}
