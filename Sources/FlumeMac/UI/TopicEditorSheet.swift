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
                    Text("Channel Topic")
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

            VStack(alignment: .leading, spacing: 10) {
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
            .padding(20)

            Divider().opacity(0.35)

            HStack {
                Button("Cancel") {
                    dismiss()
                }

                Spacer()

                Button {
                    model.setTopic(topic, networkID: networkID, bufferID: bufferID)
                    dismiss()
                } label: {
                    Label("Save Topic", systemImage: "checkmark")
                }
                .keyboardShortcut(.return, modifiers: .command)
            }
            .padding(20)
        }
        .frame(width: 440)
        .background(theme.transcriptTint.opacity(0.98))
    }
}
