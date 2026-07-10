import FlumeKit
import SwiftUI

struct ChannelListSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.flumeTheme) private var theme

    var networkID: IRCNetwork.ID
    @State private var searchText = ""

    var body: some View {
        VStack(spacing: 0) {
            header

            Divider().opacity(0.35)

            VStack(spacing: 12) {
                TextField("Search channels or topics", text: $searchText)
                    .textFieldStyle(.roundedBorder)

                if filteredChannels.isEmpty {
                    ContentUnavailableView(
                        state.isLoading ? "Loading Channels" : "No Channels",
                        systemImage: state.isLoading ? "hourglass" : "number",
                        description: Text(state.isLoading ? "Waiting for LIST replies from the server." : "Refresh the list or adjust your search.")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(filteredChannels) { channel in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(channel.name)
                                    .font(.system(size: 14, weight: .semibold))
                                Text(channel.topic.isEmpty ? "No topic" : channel.topic)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }

                            Spacer()

                            Text("\(channel.visibleUsers)")
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary)

                            Button {
                                model.joinListedChannel(channel.name, networkID: networkID)
                                dismiss()
                            } label: {
                                Label("Join", systemImage: "plus.message")
                            }
                            .controlSize(.small)
                        }
                        .padding(.vertical, 4)
                    }
                    .listStyle(.plain)
                }
            }
            .padding(16)
        }
        .frame(width: 640, height: 520)
        .background(theme.transcriptTint.opacity(0.98))
        .onAppear {
            if state.channels.isEmpty {
                model.requestChannelList(networkID: networkID)
            }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Channel List")
                    .font(.system(size: 20, weight: .semibold))
                Text(network?.name ?? "Selected network")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                model.requestChannelList(networkID: networkID)
            } label: {
                Label(state.isLoading ? "Loading" : "Refresh", systemImage: "arrow.clockwise")
            }
            .disabled(state.isLoading)

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .help("Close")
        }
        .padding(20)
    }

    private var network: IRCNetwork? {
        model.networks.first { $0.id == networkID }
    }

    private var state: ChannelListState {
        model.channelLists[networkID] ?? ChannelListState()
    }

    private var filteredChannels: [ChannelListEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            return state.channels
        }

        return state.channels.filter {
            $0.name.localizedCaseInsensitiveContains(query)
                || $0.topic.localizedCaseInsensitiveContains(query)
        }
    }
}
