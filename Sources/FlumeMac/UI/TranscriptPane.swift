import FlumeKit
import SwiftUI

struct TranscriptPane: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.flumeTheme) private var theme
    @State private var draft = ""

    var body: some View {
        BufferTranscriptPane(
            title: model.selectedBuffer?.name ?? "Select a channel",
            subtitle: model.selectedBuffer?.topic ?? "Connect to a network to begin.",
            messages: model.selectedBuffer?.messages ?? [],
            draft: $draft,
            onSend: {
                model.sendDraft(draft)
                draft = ""
            },
            toolbar: {
                HeaderButton(systemName: "magnifyingglass", help: "Command palette") {
                    model.presentCommandPalette()
                }
                HeaderButton(systemName: "macwindow.badge.plus", help: "Open buffer in window") {
                    model.detachSelectedBuffer()
                }
                HeaderButton(systemName: "bell.badge", help: "Notification rules") {
                    model.presentNotificationSettings()
                }
                HeaderButton(systemName: "slider.horizontal.3", help: "Channel settings") {
                    model.presentTopicEditor()
                }
            }
        )
    }
}

struct DetachedBufferWindow: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    var detached: DetachedBuffer?

    var body: some View {
        Group {
            if let detached, let buffer = model.buffer(for: detached) {
                let network = model.network(for: detached)
                BufferTranscriptPane(
                    title: buffer.name,
                    subtitle: [network?.name, buffer.topic.isEmpty ? nil : buffer.topic]
                        .compactMap { $0 }
                        .joined(separator: " - "),
                    messages: buffer.messages,
                    draft: $draft,
                    onSend: {
                        model.sendDraft(draft, networkID: detached.networkID, bufferID: detached.bufferID)
                        draft = ""
                    },
                    toolbar: {
                        HeaderButton(systemName: "arrow.down.right.and.arrow.up.left", help: "Return to workspace") {
                            model.selectDetachedBuffer(detached)
                            dismiss()
                        }
                        HeaderButton(systemName: "xmark", help: "Close detached buffer") {
                            model.closeDetachedBuffer(detached)
                            dismiss()
                        }
                    }
                )
            } else {
                ContentUnavailableView("Buffer Unavailable", systemImage: "macwindow")
            }
        }
        .onAppear {
            if let detached {
                model.restoreDetachedBufferScene(detached)
            }
        }
    }
}

struct BufferTranscriptPane<Toolbar: View>: View {
    var title: String
    var subtitle: String
    var messages: [IRCMessage]
    @Binding var draft: String
    var onSend: () -> Void
    @ViewBuilder var toolbar: Toolbar
    @Environment(\.flumeTheme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            Header(title: title, subtitle: subtitle) {
                toolbar
            }

            Divider().opacity(0.3)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(messages) { message in
                            MessageRow(message: message)
                                .id(message.id)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                }
                .onChange(of: messages.count) { _, _ in
                    guard let id = messages.last?.id else { return }
                    withAnimation(.smooth(duration: 0.2)) {
                        proxy.scrollTo(id, anchor: .bottom)
                    }
                }
            }

            Divider().opacity(0.3)

            CommandBar(draft: $draft, onSend: onSend)
            .padding(12)
        }
        .background(theme.transcriptTint.opacity(0.76))
    }
}

private struct Header<Toolbar: View>: View {
    var title: String
    var subtitle: String
    @ViewBuilder var toolbar: Toolbar
    @Environment(\.flumeTheme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 18, weight: .semibold))

                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            HStack(spacing: 10) {
                toolbar
            }
            .foregroundStyle(theme.accent)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }
}

private struct HeaderButton: View {
    var systemName: String
    var help: String
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .frame(width: 28, height: 28)
        }
        .buttonStyle(.borderless)
        .help(help)
    }
}

private struct MessageRow: View {
    @EnvironmentObject private var model: AppModel
    var message: IRCMessage

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(message.timestamp, style: .time)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.tertiary)
                .frame(width: 58, alignment: .leading)

            Text(prefix)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(prefixColor)
                .frame(width: 92, alignment: .leading)
                .lineLimit(1)

            VStack(alignment: .leading, spacing: 2) {
                Text(message.body)
                    .font(.system(size: 13))
                    .textSelection(.enabled)
                    .foregroundStyle(message.kind == .notice ? .secondary : .primary)

                if let inviteChannel = message.inviteChannel {
                    HStack(spacing: 8) {
                        Button {
                            model.joinInvitedChannel(inviteChannel)
                        } label: {
                            Label("Join \(inviteChannel)", systemImage: "plus.message")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button {
                            model.dismissInvite(channel: inviteChannel, sender: message.inviteSender ?? message.sender)
                        } label: {
                            Text("Dismiss")
                        }
                        .buttonStyle(.borderless)
                        .controlSize(.small)
                    }
                    .padding(.top, 3)
                }

                if let account = message.account, !account.isEmpty, account != "*" {
                    Text("@\(account)")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }

                if let metadata = message.ircv3MetadataLine {
                    Text(metadata)
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 8)
        .background(rowBackground, in: RoundedRectangle(cornerRadius: 6))
        .contextMenu {
            if message.kind != .serverNotice {
                NickActionsMenu(nick: message.sender)
            }
        }
    }

    private var prefix: String {
        switch message.kind {
        case .action:
            "* \(message.sender)"
        case .serverNotice:
            "server"
        case .notice:
            "-\(message.sender)-"
        default:
            message.sender
        }
    }

    private var prefixColor: Color {
        switch message.kind {
        case .serverNotice: .orange
        case .notice: .secondary
        case .action: .purple
        default: .primary
        }
    }

    private var rowBackground: Color {
        if message.isHighlighted {
            return .yellow.opacity(0.14)
        } else {
            switch message.kind {
            case .serverNotice:
                return Color.orange.opacity(0.10)
            case .notice:
                return Color.white.opacity(0.04)
            default:
                return Color.clear
            }
        }
    }
}

private extension IRCMessage {
    var inviteChannel: String? {
        clientOnlyTags["flume/invite-channel"]
    }

    var inviteSender: String? {
        clientOnlyTags["flume/invite-sender"]
    }

    var ircv3MetadataLine: String? {
        var parts: [String] = []
        if let label, !label.isEmpty {
            parts.append("label \(label)")
        }
        if let batch {
            if let type = batch.type, !type.isEmpty {
                parts.append("batch \(batch.id) \(type)")
            } else {
                parts.append("batch \(batch.id)")
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " - ")
    }
}

private struct CommandBar: View {
    @Binding var draft: String
    var onSend: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "chevron.right")
                .foregroundStyle(.secondary)

            TextField("Message or /command", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .lineLimit(1...4)
                .onSubmit(onSend)

            Button(action: onSend) {
                Image(systemName: "paperplane.fill")
            }
            .buttonStyle(.borderless)
            .keyboardShortcut(.return, modifiers: .command)
            .help("Send")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.black.opacity(0.20), in: RoundedRectangle(cornerRadius: 8))
    }
}
