import FlumeKit
import SwiftUI

struct ServerSettingsSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.flumeTheme) private var theme
    @State private var draft: ServerSettingsDraft
    @State private var portText: String
    @State private var capabilityText: String
    @State private var autoJoinText: String
    @State private var certificatePolicyMode: CertificatePolicyMode
    @State private var pinnedCertificateFingerprint: String

    init(draft: ServerSettingsDraft) {
        _draft = State(initialValue: draft)
        _portText = State(initialValue: "\(draft.port)")
        _capabilityText = State(initialValue: draft.requestedCapabilities.joined(separator: " "))
        _autoJoinText = State(initialValue: draft.autoJoinChannels.joined(separator: ", "))
        _certificatePolicyMode = State(initialValue: CertificatePolicyMode(policy: draft.certificatePolicy))
        _pinnedCertificateFingerprint = State(initialValue: draft.certificatePolicy.pinnedFingerprint ?? "")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(draft.networkID == nil ? "Add Server" : "Server Settings")
                        .font(.system(size: 20, weight: .semibold))
                    Text(draft.host)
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
                Section("Network") {
                    TextField("Name", text: $draft.name)
                    TextField("Host", text: $draft.host)

                    HStack {
                        TextField("Port", text: $portText)
                            .frame(width: 90)
                        Toggle("Use TLS", isOn: $draft.useTLS)
                    }

                    if draft.useTLS {
                        Picker("Certificate", selection: $certificatePolicyMode) {
                            ForEach(CertificatePolicyMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }

                        if certificatePolicyMode == .pinnedLeafSHA256 {
                            TextField("Leaf SHA-256 fingerprint", text: $pinnedCertificateFingerprint)
                                #if os(iOS)
                                .autocorrectionDisabled()
                                #endif
                        }
                    }

                    Toggle("Connect on launch", isOn: $draft.autoConnect)
                }

                Section("Identity") {
                    Picker("Profile", selection: Binding(
                        get: { draft.selectedIdentityProfileID },
                        set: { draft.selectIdentityProfile($0) }
                    )) {
                        ForEach(draft.identityProfiles) { profile in
                            Text(profile.name).tag(Optional(profile.id))
                        }
                    }

                    TextField("Profile name", text: Binding(
                        get: { draft.selectedIdentityProfileName },
                        set: { draft.setSelectedIdentityProfileName($0) }
                    ))

                    HStack {
                        Button {
                            draft.addIdentityProfile()
                        } label: {
                            Label("Add Profile", systemImage: "plus")
                        }

                        Button(role: .destructive) {
                            draft.removeSelectedIdentityProfile()
                        } label: {
                            Label("Remove", systemImage: "minus")
                        }
                        .disabled(draft.identityProfiles.count <= 1)
                    }

                    TextField("Nickname", text: $draft.nickname)
                    if let nicknameError {
                        Text(nicknameError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    } else {
                        Text("Unicode nicknames are prepared using the RFC 8266 PRECIS Nickname profile.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    TextField("Username", text: $draft.username)
                    TextField("Real name", text: $draft.realName)
                    SecureField("Server password", text: $draft.password)
                }

                Section("Authentication") {
                    TextField("SASL account", text: $draft.saslUsername)
                    SecureField("SASL password", text: $draft.saslPassword)
                    Text("SASL PLAIN is requested automatically when a SASL password is set.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Channels") {
                    TextField("Auto-join channels", text: $autoJoinText, axis: .vertical)
                        .lineLimit(1...4)
                    Text("Separate channels with commas or spaces. Bare names are saved with #.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("IRCv3") {
                    TextField("Requested capabilities", text: $capabilityText, axis: .vertical)
                        .lineLimit(2...5)
                    Text("Requesting modern IRCv3 capabilities enables server time, message tags, account tags, richer joins, nick changes, invite notifications, and better member lists when the server supports them.")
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
                    Label("Save", systemImage: "checkmark")
                }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!canSave)
            }
            .padding(20)
        }
        .frame(width: 460)
        .background(theme.transcriptTint.opacity(0.96))
    }

    private var canSave: Bool {
        !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !draft.host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        preparedNickname != nil &&
        UInt16(portText) != nil
    }

    private var preparedNickname: String? {
        try? PRECIS.prepareNickname(draft.nickname)
    }

    private var nicknameError: String? {
        do {
            _ = try PRECIS.prepareNickname(draft.nickname)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private func save() {
        guard let port = UInt16(portText), let preparedNickname else {
            return
        }

        draft.port = port
        draft.nickname = preparedNickname
        draft.certificatePolicy = draft.useTLS ? certificatePolicyMode.policy(fingerprint: pinnedCertificateFingerprint) : .systemTrust
        draft.upsertCurrentIdentityProfile()
        draft.requestedCapabilities = IRCCapabilityProfile.normalized(
            capabilityText.split(separator: " ").map(String.init)
        )
        draft.autoJoinChannels = normalizedAutoJoinChannels(from: autoJoinText)
        model.saveServerSettings(draft)
        dismiss()
    }

    private func normalizedAutoJoinChannels(from text: String) -> [String] {
        var seen = Set<String>()
        return text
            .split { character in
                character == "," || character.isWhitespace
            }
            .compactMap { rawChannel in
                let channel = String(rawChannel).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !channel.isEmpty else {
                    return nil
                }

                let normalized = isChannelName(channel) ? channel : "#\(channel)"
                guard seen.insert(normalized.lowercased()).inserted else {
                    return nil
                }
                return normalized
            }
    }

    private func isChannelName(_ value: String) -> Bool {
        value.hasPrefix("#") || value.hasPrefix("&") || value.hasPrefix("+") || value.hasPrefix("!")
    }
}

private enum CertificatePolicyMode: String, CaseIterable, Identifiable {
    case systemTrust
    case pinnedLeafSHA256
    case allowUntrustedCertificates

    var id: String { rawValue }

    init(policy: IRCCertificatePolicy) {
        switch policy {
        case .systemTrust:
            self = .systemTrust
        case .pinnedLeafSHA256:
            self = .pinnedLeafSHA256
        case .allowUntrustedCertificates:
            self = .allowUntrustedCertificates
        }
    }

    var title: String {
        switch self {
        case .systemTrust:
            "System Trust"
        case .pinnedLeafSHA256:
            "Pinned Leaf SHA-256"
        case .allowUntrustedCertificates:
            "Allow Untrusted"
        }
    }

    func policy(fingerprint: String) -> IRCCertificatePolicy {
        switch self {
        case .systemTrust:
            .systemTrust
        case .pinnedLeafSHA256:
            .pinnedLeafSHA256(fingerprint)
        case .allowUntrustedCertificates:
            .allowUntrustedCertificates
        }
    }
}

private extension IRCCertificatePolicy {
    var pinnedFingerprint: String? {
        if case .pinnedLeafSHA256(let fingerprint) = self {
            return fingerprint
        }
        return nil
    }
}
