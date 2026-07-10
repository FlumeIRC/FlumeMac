import FlumeKit
import SwiftUI

struct TopicEditorSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.flumeTheme) private var theme

    var networkID: IRCNetwork.ID
    var bufferID: IRCBuffer.ID
    var channelName: String
    @State private var topic: String
    @State private var inviteOnly = false
    @State private var moderated = false
    @State private var noExternalMessages = false
    @State private var privateChannel = false
    @State private var secret = false
    @State private var topicProtected = false
    @State private var key = ""
    @State private var userLimit = ""

    init(networkID: IRCNetwork.ID, bufferID: IRCBuffer.ID, channelName: String, initialTopic: String) {
        self.networkID = networkID
        self.bufferID = bufferID
        self.channelName = channelName
        _topic = State(initialValue: initialTopic)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Channel Settings")
                        .font(.system(size: 20, weight: .semibold))
                    Text(channelName)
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
                Section("Topic") {
                    TextEditor(text: $topic)
                        .font(.system(size: 14))
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 120)
                        .padding(10)
                        .background(theme.sidebarTint.opacity(0.38), in: RoundedRectangle(cornerRadius: 8))

                    Text("Leave empty to clear the topic.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Enable Common Modes") {
                    Toggle("Set +i Invite only", isOn: $inviteOnly)
                    Toggle("Set +m Moderated", isOn: $moderated)
                    Toggle("Set +n Block external messages", isOn: $noExternalMessages)
                    Toggle("Set +p Private", isOn: $privateChannel)
                    Toggle("Set +s Secret", isOn: $secret)
                    Toggle("Set +t Only operators can set topic", isOn: $topicProtected)
                    Text("Unchecked toggles are left unchanged. Use /mode for removing modes until mode state tracking is added.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Parameterized Modes") {
                    TextField("+k Channel key", text: $key)
                    TextField("+l User limit", text: $userLimit)
                    Text("Saving sends only the mode changes requested in this sheet. Leave key/limit empty to avoid changing those modes.")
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
                    dismiss()
                } label: {
                    Label("Save Channel Settings", systemImage: "checkmark")
                }
                .keyboardShortcut(.return, modifiers: .command)
            }
            .padding(20)
        }
        .frame(width: 520)
        .background(theme.transcriptTint.opacity(0.98))
    }

    private func save() {
        model.setTopic(topic, networkID: networkID, bufferID: bufferID)
        model.applyChannelModeChanges(modeChanges, networkID: networkID, bufferID: bufferID)
    }

    private var modeChanges: [ChannelModeChange] {
        var changes: [ChannelModeChange] = []
        if inviteOnly {
            changes.append(ChannelModeChange(mode: "i", isEnabled: true))
        }
        if moderated {
            changes.append(ChannelModeChange(mode: "m", isEnabled: true))
        }
        if noExternalMessages {
            changes.append(ChannelModeChange(mode: "n", isEnabled: true))
        }
        if privateChannel {
            changes.append(ChannelModeChange(mode: "p", isEnabled: true))
        }
        if secret {
            changes.append(ChannelModeChange(mode: "s", isEnabled: true))
        }
        if topicProtected {
            changes.append(ChannelModeChange(mode: "t", isEnabled: true))
        }

        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedKey.isEmpty {
            changes.append(ChannelModeChange(mode: "k", isEnabled: true, argument: trimmedKey))
        }

        let trimmedLimit = userLimit.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedLimit.isEmpty {
            changes.append(ChannelModeChange(mode: "l", isEnabled: true, argument: trimmedLimit))
        }

        return changes
    }
}
