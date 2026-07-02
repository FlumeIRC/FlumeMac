import FlumeKit
import SwiftUI

struct NetworkSidebar: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.flumeTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Flume")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                Spacer()
                HStack(spacing: 8) {
                    WorkspaceLayoutMenu()

                    Button {
                        model.presentServerSettings()
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.borderless)
                    .help("Add network")
                }
                .foregroundStyle(theme.accent)
            }
            .padding(.horizontal, 16)
            .padding(.top, 18)

            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(model.networks) { network in
                        Button {
                            model.select(network: network)
                        } label: {
                            NetworkRow(
                                network: network,
                                isSelected: model.selection.networkID == network.id
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
            }

            ThemeStrip()
                .padding([.horizontal, .bottom], 12)
        }
    }
}

private struct NetworkRow: View {
    var network: IRCNetwork
    var isSelected: Bool
    @Environment(\.flumeTheme) private var theme

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(network.connectionState.color)
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 2) {
                Text(network.name)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                Text(network.serverAddress)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            if network.unreadCount > 0 {
                UnreadBadge(count: network.unreadCount)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background {
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? theme.accent.opacity(0.24) : .clear)
        }
    }
}

private struct ThemeStrip: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            ForEach(model.allThemes) { theme in
                Button {
                    model.selectedThemeID = theme.id
                } label: {
                    Circle()
                        .fill(theme.accent)
                        .overlay {
                            if model.selectedThemeID == theme.id {
                                Circle().stroke(.white.opacity(0.85), lineWidth: 2)
                            }
                        }
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .help(theme.name)
            }

            Spacer()

            Button {
                model.presentThemeEditor()
            } label: {
                Image(systemName: "paintpalette")
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .help("Edit themes")
        }
        .padding(8)
        .background(.black.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
    }
}
