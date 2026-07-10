import FlumeKit
import SwiftUI

struct NotificationSettingsSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.flumeTheme) private var theme

    @State private var settings: NotificationSettings
    private let networks: [IRCNetwork]
    @State private var keywordText: String
    @State private var mutedSenderText: String

    init(settings: NotificationSettings, networks: [IRCNetwork]) {
        self.networks = networks
        _settings = State(initialValue: settings)
        _keywordText = State(initialValue: settings.keywords.joined(separator: ", "))
        _mutedSenderText = State(initialValue: settings.mutedSenders.joined(separator: ", "))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Notification Rules")
                        .font(.system(size: 20, weight: .semibold))
                    Text("Highlights are applied before unread counts and transcript rendering.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
                .help("Close")
            }
            .padding(20)

            Divider().opacity(0.35)

            Form {
                Section("Highlighting") {
                    Toggle("Enable notification rules", isOn: $settings.isEnabled)
                    Toggle("Highlight mentions of my nickname", isOn: $settings.highlightsMentions)
                    Toggle("Highlight direct messages", isOn: $settings.highlightsDirectMessages)
                }

                Section("Keywords") {
                    TextField("Keywords", text: $keywordText, axis: .vertical)
                        .lineLimit(1...4)
                    Text("Separate keywords with commas or new lines.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Muted Senders") {
                    TextField("Nicknames", text: $mutedSenderText, axis: .vertical)
                        .lineLimit(1...4)
                    Text("Messages from these nicknames are never highlighted by notification rules.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Channel Overrides") {
                    if channelRows.isEmpty {
                        Text("Join or add channels to configure per-channel notification behavior.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(channelRows) { row in
                            Picker(row.title, selection: channelModeBinding(networkID: row.networkID, bufferID: row.bufferID)) {
                                ForEach(ChannelNotificationMode.allCases, id: \.self) { mode in
                                    Text(mode.title).tag(mode)
                                }
                            }
                        }
                    }

                    Text("Muted channels still receive messages, but they do not increment unread counts or trigger highlights.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .padding(20)

            Divider().opacity(0.35)

            HStack {
                Button("Cancel") {
                    dismiss()
                }

                Spacer()

                Button {
                    save()
                } label: {
                    Label("Save Rules", systemImage: "checkmark")
                }
                .keyboardShortcut(.return, modifiers: .command)
            }
            .padding(20)
        }
        .frame(width: 460)
        .background(theme.transcriptTint.opacity(0.98))
    }

    private func save() {
        settings.keywords = parsedList(keywordText)
        settings.mutedSenders = parsedList(mutedSenderText)
        model.saveNotificationSettings(settings)
        dismiss()
    }

    private var channelRows: [ChannelNotificationRow] {
        networks.flatMap { network in
            network.buffers
                .filter { $0.kind == .channel }
                .map { buffer in
                    ChannelNotificationRow(
                        networkID: network.id,
                        bufferID: buffer.id,
                        title: "\(network.name) — \(buffer.name)"
                    )
                }
        }
    }

    private func channelModeBinding(networkID: IRCNetwork.ID, bufferID: IRCBuffer.ID) -> Binding<ChannelNotificationMode> {
        Binding {
            settings.channelMode(networkID: networkID, bufferID: bufferID)
        } set: { mode in
            settings.setChannelMode(mode, networkID: networkID, bufferID: bufferID)
        }
    }

    private func parsedList(_ text: String) -> [String] {
        var seen = Set<String>()
        return text
            .split { character in
                character == "," || character.isNewline
            }
            .compactMap { value in
                let normalized = String(value).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard !normalized.isEmpty, seen.insert(normalized).inserted else {
                    return nil
                }
                return normalized
            }
    }
}

private struct ChannelNotificationRow: Identifiable {
    var networkID: IRCNetwork.ID
    var bufferID: IRCBuffer.ID
    var title: String

    var id: String {
        "\(networkID.uuidString):\(bufferID.uuidString)"
    }
}
