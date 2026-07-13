import Foundation
import FlumeKit
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    @Published var networks: [IRCNetwork] {
        didSet { persistWorkspace() }
    }
    @Published var selection: BufferSelection {
        didSet { persistWorkspace() }
    }
    @Published var selectedThemeID: FlumeTheme.ID {
        didSet { persistWorkspace() }
    }
    @Published var customThemes: [CustomFlumeTheme] {
        didSet { persistWorkspace() }
    }
    @Published var scripts: [ScriptDefinition] {
        didSet { persistWorkspace() }
    }
    @Published var hooks: [HookDefinition] {
        didSet { persistWorkspace() }
    }
    @Published var notificationSettings: NotificationSettings {
        didSet { persistWorkspace() }
    }
    @Published var presentedSheet: SheetDestination?
    @Published var commandAliases: [String: String] {
        didSet { persistWorkspace() }
    }
    @Published var workspaceLayout: WorkspaceLayout {
        didSet { persistWorkspace() }
    }
    @Published var channelLists: [IRCNetwork.ID: ChannelListState] = [:]

    private let eventPipeline = ScriptEventPipeline()
    private let workspaceStore = LocalWorkspaceStore()
    private let credentialStore = NetworkCredentialStore()
    private let platformNotifications: any PlatformNotificationDelivering
    private lazy var scriptRuntime = JavaScriptCoreScriptRuntime(secretProvider: credentialStore)
    private var sessions: [IRCNetwork.ID: IRCSession] = [:]
    private var sessionTasks: [IRCNetwork.ID: Task<Void, Never>] = [:]
    private var activeBatches: [IRCNetwork.ID: [String: IRCBatchReference]] = [:]
    private var didFinishInitializing = false
    private var isWorkspacePersistenceEnabled = true

    convenience init() {
        let storedSnapshot = try? LocalWorkspaceStore().load()
        let initialNetworks = storedSnapshot?.networks ?? IRCNetwork.sampleData
        let initialTheme = FlumeTheme.presets[0]

        self.init(
            networks: initialNetworks,
            selection: storedSnapshot?.selection ?? BufferSelection(
                networkID: initialNetworks[0].id,
                bufferID: initialNetworks[0].buffers.first?.id
            ),
            selectedThemeID: storedSnapshot?.selectedThemeID ?? initialTheme.id,
            customThemes: storedSnapshot?.customThemes ?? [],
            scripts: storedSnapshot?.scripts ?? ScriptDefinition.sampleScripts,
            hooks: storedSnapshot?.hooks ?? HookDefinition.sampleHooks,
            notificationSettings: storedSnapshot?.notificationSettings ?? NotificationSettings(),
            commandAliases: storedSnapshot?.commandAliases ?? [:],
            workspaceLayout: storedSnapshot?.layout ?? .default,
            platformNotifications: PlatformNotificationService(),
            connectAutoConnectNetworks: true,
            enableWorkspacePersistence: true
        )
    }

    init(
        networks initialNetworks: [IRCNetwork],
        selection initialSelection: BufferSelection? = nil,
        selectedThemeID initialThemeID: FlumeTheme.ID = FlumeTheme.presets[0].id,
        customThemes initialCustomThemes: [CustomFlumeTheme] = [],
        scripts initialScripts: [ScriptDefinition] = [],
        hooks initialHooks: [HookDefinition] = [],
        notificationSettings initialNotificationSettings: NotificationSettings = NotificationSettings(),
        commandAliases initialCommandAliases: [String: String] = [:],
        workspaceLayout initialWorkspaceLayout: WorkspaceLayout = .default,
        platformNotifications: any PlatformNotificationDelivering = NoOpPlatformNotificationService(),
        connectAutoConnectNetworks shouldConnectAutoConnectNetworks: Bool = false,
        enableWorkspacePersistence shouldEnableWorkspacePersistence: Bool = false
    ) {
        let safeNetworks = initialNetworks.isEmpty ? IRCNetwork.sampleData : initialNetworks

        networks = safeNetworks
        selection = initialSelection ?? BufferSelection(
            networkID: safeNetworks[0].id,
            bufferID: safeNetworks[0].buffers.first?.id
        )
        selectedThemeID = initialThemeID
        customThemes = initialCustomThemes
        scripts = initialScripts
        hooks = initialHooks
        notificationSettings = initialNotificationSettings
        self.platformNotifications = platformNotifications
        presentedSheet = nil
        commandAliases = initialCommandAliases
        workspaceLayout = initialWorkspaceLayout
        isWorkspacePersistenceEnabled = shouldEnableWorkspacePersistence
        didFinishInitializing = true
        normalizeSelection()
        pruneDetachedBuffers()
        migratePersistedCredentialsToKeychainIfNeeded()
        platformNotifications.requestAuthorization()
        if shouldConnectAutoConnectNetworks {
            connectAutoConnectNetworks()
        }
    }

    var selectedTheme: FlumeTheme {
        allThemes.first { $0.id == selectedThemeID } ?? FlumeTheme.presets[0]
    }

    var allThemes: [FlumeTheme] {
        FlumeTheme.presets + customThemes.map(\.theme)
    }

    var selectedNetwork: IRCNetwork? {
        networks.first { $0.id == selection.networkID }
    }

    var selectedBuffer: IRCBuffer? {
        selectedNetwork?.buffers.first { $0.id == selection.bufferID }
    }

    var selectedMembers: [ChannelMember] {
        selectedBuffer?.members ?? []
    }

    var canModerateSelectedChannel: Bool {
        guard
            selectedBuffer?.kind == .channel,
            let ownNickname = selectedNetwork?.serverConfiguration?.nickname,
            let ownMember = selectedMembers.first(where: {
                $0.nick.caseInsensitiveCompare(ownNickname) == .orderedSame
            })
        else {
            return false
        }

        return !ownMember.modes.isDisjoint(with: [.owner, .admin, .operatorUser])
    }

    var detachedBuffers: [DetachedBuffer] {
        workspaceLayout.detachedBuffers
    }

    var paletteItems: [CommandPaletteItem] {
        var items: [CommandPaletteItem] = [
            CommandPaletteItem(title: "Add Server", subtitle: "Create a new IRC network", systemImage: "plus.circle", action: { [weak self] in
                self?.presentServerSettings()
            }),
            CommandPaletteItem(title: "Edit Server", subtitle: selectedNetwork?.name ?? "Selected network", systemImage: "slider.horizontal.3", action: { [weak self] in
                self?.presentServerSettings(for: self?.selectedNetwork)
            }),
            CommandPaletteItem(title: "Connect", subtitle: selectedNetwork?.serverAddress ?? "Selected network", systemImage: "play.fill", action: { [weak self] in
                self?.connectSelectedNetwork()
            }),
            CommandPaletteItem(title: "Disconnect", subtitle: selectedNetwork?.serverAddress ?? "Selected network", systemImage: "stop.fill", action: { [weak self] in
                self?.disconnectSelectedNetwork()
            }),
            CommandPaletteItem(title: "Filters & Hooks", subtitle: "Edit event rules", systemImage: "line.3.horizontal.decrease.circle", action: { [weak self] in
                self?.presentScriptEditor()
            }),
            CommandPaletteItem(title: "Theme Editor", subtitle: selectedTheme.name, systemImage: "paintpalette", action: { [weak self] in
                self?.presentThemeEditor()
            }),
            CommandPaletteItem(title: "Open Buffer in Window", subtitle: selectedBuffer?.name ?? "Selected buffer", systemImage: "macwindow.badge.plus", action: { [weak self] in
                self?.detachSelectedBuffer()
            })
        ]

        for network in networks {
            items.append(
                CommandPaletteItem(title: "Switch to \(network.name)", subtitle: network.serverAddress, systemImage: "server.rack", action: { [weak self] in
                    self?.select(network: network)
                })
            )

            for buffer in network.buffers {
                items.append(
                    CommandPaletteItem(title: buffer.name, subtitle: network.name, systemImage: buffer.systemImageName, action: { [weak self] in
                        self?.select(buffer: buffer, in: network)
                    })
                )
            }
        }

        for alias in commandAliases.keys.sorted() {
            items.append(
                CommandPaletteItem(title: "/\(alias)", subtitle: commandAliases[alias] ?? "", systemImage: "text.badge.star", action: { [weak self] in
                    self?.sendDraft("/\(alias)")
                })
            )
        }

        return items
    }

    func select(network: IRCNetwork) {
        selection = BufferSelection(networkID: network.id, bufferID: network.buffers.first?.id)
        clearUnread(networkID: network.id, bufferID: network.buffers.first?.id)
    }

    func select(buffer: IRCBuffer, in network: IRCNetwork) {
        selection = BufferSelection(networkID: network.id, bufferID: buffer.id)
        clearUnread(networkID: network.id, bufferID: buffer.id)
    }

    func presentServerSettings(for network: IRCNetwork? = nil) {
        presentedSheet = .serverSettings(networkID: network?.id)
    }

    func presentCommandPalette() {
        presentedSheet = .commandPalette
    }

    func presentScriptEditor() {
        presentedSheet = .scriptEditor
    }

    func presentThemeEditor() {
        presentedSheet = .themeEditor
    }

    func presentNotificationSettings() {
        presentedSheet = .notificationSettings
    }

    func presentChannelList() {
        presentedSheet = .channelList(networkID: selection.networkID)
    }

    func presentTopicEditor() {
        guard let bufferID = selection.bufferID, selectedBuffer?.kind == .channel else {
            return
        }

        presentedSheet = .topicEditor(networkID: selection.networkID, bufferID: bufferID)
    }

    func saveScripts(_ updatedScripts: [ScriptDefinition]) {
        scripts = updatedScripts
    }

    func saveAutomation(scripts updatedScripts: [ScriptDefinition], hooks updatedHooks: [HookDefinition]) {
        scripts = updatedScripts
        hooks = updatedHooks
    }

    func workspaceSnapshot() -> WorkspaceSnapshot {
        WorkspaceSnapshot(
            networks: networks,
            selection: selection,
            selectedThemeID: selectedThemeID,
            customThemes: customThemes,
            scripts: scripts,
            hooks: hooks,
            notificationSettings: notificationSettings,
            commandAliases: commandAliases,
            layout: workspaceLayout
        )
    }

    func saveScriptSecret(name: String, value: String) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            appendServerMessage("Keychain secret name cannot be empty.", networkID: selection.networkID)
            return
        }

        credentialStore.saveScriptSecret(named: trimmedName, value: value)
        appendServerMessage("Saved keychain secret \(trimmedName).", networkID: selection.networkID)
    }

    func deleteScriptSecret(name: String) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            appendServerMessage("Keychain secret name cannot be empty.", networkID: selection.networkID)
            return
        }

        credentialStore.deleteScriptSecret(named: trimmedName)
        appendServerMessage("Deleted keychain secret \(trimmedName).", networkID: selection.networkID)
    }

    func scriptSecret(named name: String, for scriptID: ScriptDefinition.ID) -> String? {
        guard let script = scripts.first(where: { $0.id == scriptID }),
              script.allowsKeychainSecret(named: name)
        else {
            return nil
        }

        return credentialStore.scriptSecret(named: name)
    }

    func saveNotificationSettings(_ updatedSettings: NotificationSettings) {
        notificationSettings = updatedSettings
    }

    func saveCustomThemes(_ updatedThemes: [CustomFlumeTheme], selectedThemeID: FlumeTheme.ID?) {
        customThemes = updatedThemes
        if let selectedThemeID {
            self.selectedThemeID = selectedThemeID
        } else if !allThemes.contains(where: { $0.id == self.selectedThemeID }) {
            self.selectedThemeID = FlumeTheme.presets[0].id
        }
    }

    func serverSettingsDraft(for networkID: IRCNetwork.ID?) -> ServerSettingsDraft {
        let network = networks.first { $0.id == networkID }
        let credentials = network.map { credentialStore.credentials(for: $0.id) } ?? NetworkCredentials()
        return ServerSettingsDraft(network: network, credentials: credentials)
    }

    func handleRawMessageForTesting(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        routeRawMessage(raw, networkID: networkID)
    }

    func requestWhois(for nick: String, networkID: IRCNetwork.ID? = nil) {
        let targetNetworkID = networkID ?? selection.networkID
        guard let session = sessions[targetNetworkID] else {
            appendServerMessage("Not connected.", networkID: targetNetworkID)
            return
        }

        let trimmedNick = nick.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedNick.isEmpty else {
            return
        }

        appendServerMessage("WHOIS \(trimmedNick)...", networkID: targetNetworkID)
        Task { [session] in
            try? await session.sendCommand("WHOIS", parameters: [trimmedNick])
        }
    }

    func joinInvitedChannel(_ channel: String, networkID: IRCNetwork.ID? = nil) {
        let targetNetworkID = networkID ?? selection.networkID
        let channelName = normalizedChannelName(channel)
        ensureChannel(named: channelName, networkID: targetNetworkID)
        selectChannel(named: channelName, networkID: targetNetworkID)

        guard let session = sessions[targetNetworkID] else {
            appendServerMessage("Queued invite target \(channelName), but the network is disconnected.", networkID: targetNetworkID)
            return
        }

        appendServerMessage("Joining invited channel \(channelName)...", networkID: targetNetworkID)
        Task { [session] in
            try? await session.sendCommand("JOIN", parameters: [channelName])
        }
    }

    func requestChannelList(networkID: IRCNetwork.ID? = nil) {
        let targetNetworkID = networkID ?? selection.networkID
        guard let session = sessions[targetNetworkID] else {
            appendServerMessage("Connect before requesting the channel list.", networkID: targetNetworkID)
            return
        }

        channelLists[targetNetworkID] = ChannelListState(isLoading: true, channels: [])
        appendServerMessage("Requesting channel list...", networkID: targetNetworkID)
        Task { [session] in
            try? await session.sendCommand("LIST")
        }
    }

    func joinListedChannel(_ channel: String, networkID: IRCNetwork.ID? = nil) {
        let targetNetworkID = networkID ?? selection.networkID
        let channelName = normalizedChannelName(channel)
        ensureChannel(named: channelName, networkID: targetNetworkID)
        selectChannel(named: channelName, networkID: targetNetworkID)

        guard let session = sessions[targetNetworkID] else {
            appendServerMessage("Queued channel \(channelName), but the network is disconnected.", networkID: targetNetworkID)
            return
        }

        appendServerMessage("Joining \(channelName)...", networkID: targetNetworkID)
        Task { [session] in
            try? await session.sendCommand("JOIN", parameters: [channelName])
        }
    }

    func dismissInvite(channel: String, sender: String, networkID: IRCNetwork.ID? = nil) {
        let targetNetworkID = networkID ?? selection.networkID
        appendServerMessage("Dismissed invite from \(sender) to \(channel).", networkID: targetNetworkID)
    }

    func openQuery(with nick: String, networkID: IRCNetwork.ID? = nil) {
        let targetNetworkID = networkID ?? selection.networkID
        let trimmedNick = nick.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedNick.isEmpty,
              let network = networks.first(where: { $0.id == targetNetworkID })
        else {
            return
        }

        ensureBuffer(named: trimmedNick, kind: .query, networkID: targetNetworkID)
        selectChannel(named: trimmedNick, networkID: network.id)
    }

    func setMemberMode(_ mode: MemberMode, enabled: Bool, nick: String, networkID: IRCNetwork.ID? = nil) {
        guard let modeCharacter = mode.modeCharacter else {
            return
        }

        let targetNetworkID = networkID ?? selection.networkID
        guard let channel = selectedChannelName(networkID: targetNetworkID),
              let session = sessions[targetNetworkID]
        else {
            appendServerMessage("Select a channel before changing member modes.", networkID: targetNetworkID)
            return
        }

        let sign = enabled ? "+" : "-"
        sendModeChange(channel: channel, mode: "\(sign)\(modeCharacter)", arguments: [nick], networkID: targetNetworkID, session: session)
    }

    func kickMember(_ nick: String, networkID: IRCNetwork.ID? = nil) {
        let targetNetworkID = networkID ?? selection.networkID
        guard let channel = selectedChannelName(networkID: targetNetworkID),
              let session = sessions[targetNetworkID]
        else {
            appendServerMessage("Select a channel before kicking a member.", networkID: targetNetworkID)
            return
        }

        sendKick(channel: channel, nick: nick, reason: "Requested", networkID: targetNetworkID, session: session)
    }

    func banMember(_ nick: String, networkID: IRCNetwork.ID? = nil) {
        let targetNetworkID = networkID ?? selection.networkID
        guard let channel = selectedChannelName(networkID: targetNetworkID),
              let session = sessions[targetNetworkID]
        else {
            appendServerMessage("Select a connected channel before banning a member.", networkID: targetNetworkID)
            return
        }

        let mask = banMask(for: nick)
        sendModeChange(channel: channel, mode: "+b", arguments: [mask], networkID: targetNetworkID, session: session)
    }

    func kickBanMember(_ nick: String, networkID: IRCNetwork.ID? = nil) {
        let targetNetworkID = networkID ?? selection.networkID
        guard let channel = selectedChannelName(networkID: targetNetworkID),
              let session = sessions[targetNetworkID]
        else {
            appendServerMessage("Select a connected channel before kick-banning a member.", networkID: targetNetworkID)
            return
        }

        let mask = banMask(for: nick)
        appendServerMessage("Banning \(mask) and kicking \(nick) from \(channel)...", networkID: targetNetworkID)
        Task { [session] in
            try? await session.sendCommand("MODE", parameters: [channel, "+b", mask])
            try? await session.sendCommand("KICK", parameters: [channel, nick], trailing: "Requested")
        }
    }

    func sendCTCP(_ command: String, to nick: String, networkID: IRCNetwork.ID? = nil) {
        let targetNetworkID = networkID ?? selection.networkID
        guard let session = sessions[targetNetworkID] else {
            appendServerMessage("Not connected.", networkID: targetNetworkID)
            return
        }

        let trimmedNick = nick.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCommand = command.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !trimmedNick.isEmpty, !trimmedCommand.isEmpty else {
            return
        }

        appendServerMessage("Sending CTCP \(trimmedCommand) to \(trimmedNick)...", networkID: targetNetworkID)
        Task { [session] in
            try? await session.sendQueued(
                RawIRCMessage(
                    command: IRCCommand("PRIVMSG"),
                    parameters: [trimmedNick],
                    trailing: IRCCTCPMessage.parse("\u{1}\(trimmedCommand)\u{1}")?.encoded
                )
            )
        }
    }

    func leaveChannel(networkID: IRCNetwork.ID, bufferID: IRCBuffer.ID) {
        guard
            let buffer = buffer(networkID: networkID, bufferID: bufferID),
            buffer.kind == .channel,
            let session = sessions[networkID]
        else {
            appendServerMessage("Not connected.", networkID: networkID)
            return
        }

        Task { [session] in
            try? await session.sendCommand("PART", parameters: [buffer.name])
        }
    }

    func resetWorkspaceLayout() {
        workspaceLayout.reset()
    }

    func clearScrollback() {
        for networkIndex in networks.indices {
            var clearedUnread = 0
            for bufferIndex in networks[networkIndex].buffers.indices {
                clearedUnread += networks[networkIndex].buffers[bufferIndex].unreadCount
                networks[networkIndex].buffers[bufferIndex].messages.removeAll()
                networks[networkIndex].buffers[bufferIndex].unreadCount = 0
            }
            networks[networkIndex].unreadCount = max(0, networks[networkIndex].unreadCount - clearedUnread)
        }
        persistWorkspace()
    }

    func applyWorkspaceSnapshot(_ snapshot: WorkspaceSnapshot) async {
        let restored = snapshot.normalizedForRuntime()
        let shouldPersist = isWorkspacePersistenceEnabled
        let activeSessions = sessions

        isWorkspacePersistenceEnabled = false
        for session in activeSessions.values {
            await session.disconnect()
        }
        sessionTasks.values.forEach { $0.cancel() }
        sessions.removeAll()
        sessionTasks.removeAll()
        activeBatches.removeAll()
        channelLists.removeAll()

        networks = restored.networks
        selection = restored.selection
        selectedThemeID = restored.selectedThemeID
        customThemes = restored.customThemes ?? []
        scripts = restored.scripts
        hooks = restored.hooks ?? []
        notificationSettings = restored.notificationSettings ?? NotificationSettings()
        commandAliases = restored.commandAliases
        workspaceLayout = restored.layout ?? .default
        normalizeSelection()
        pruneDetachedBuffers()
        isWorkspacePersistenceEnabled = shouldPersist
        if shouldPersist {
            persistWorkspace()
        }
    }

    @discardableResult
    func detachSelectedBuffer() -> DetachedBuffer? {
        guard let bufferID = selection.bufferID else {
            return nil
        }

        return detachBuffer(networkID: selection.networkID, bufferID: bufferID)
    }

    @discardableResult
    func detachBuffer(networkID: IRCNetwork.ID, bufferID: IRCBuffer.ID) -> DetachedBuffer {
        let detached = DetachedBuffer(networkID: networkID, bufferID: bufferID)
        if !workspaceLayout.detachedBuffers.contains(detached) {
            workspaceLayout.detachedBuffers.append(detached)
        }
        return detached
    }

    func closeDetachedBuffer(_ detached: DetachedBuffer) {
        workspaceLayout.detachedBuffers.removeAll { $0 == detached }
    }

    func restoreDetachedBufferScene(_ detached: DetachedBuffer) {
        guard buffer(for: detached) != nil else {
            pruneDetachedBuffers()
            return
        }

        if !workspaceLayout.detachedBuffers.contains(detached) {
            workspaceLayout.detachedBuffers.append(detached)
        }
    }

    func selectDetachedBuffer(_ detached: DetachedBuffer) {
        selection = BufferSelection(networkID: detached.networkID, bufferID: detached.bufferID)
        clearUnread(networkID: detached.networkID, bufferID: detached.bufferID)
        closeDetachedBuffer(detached)
    }

    func buffer(for detached: DetachedBuffer) -> IRCBuffer? {
        networks
            .first { $0.id == detached.networkID }?
            .buffers
            .first { $0.id == detached.bufferID }
    }

    func buffer(networkID: IRCNetwork.ID, bufferID: IRCBuffer.ID) -> IRCBuffer? {
        networks
            .first { $0.id == networkID }?
            .buffers
            .first { $0.id == bufferID }
    }

    func network(for detached: DetachedBuffer) -> IRCNetwork? {
        networks.first { $0.id == detached.networkID }
    }

    func saveServerSettings(_ draft: ServerSettingsDraft) {
        let networkID = draft.networkID ?? UUID()
        let configuration = IRCServerConfiguration(
            host: draft.host,
            port: draft.port,
            useTLS: draft.useTLS,
            certificatePolicy: draft.certificatePolicy,
            nickname: draft.nickname,
            username: draft.username.isEmpty ? draft.nickname : draft.username,
            realName: draft.realName.isEmpty ? draft.nickname : draft.realName,
            identityProfiles: draft.identityProfiles,
            selectedIdentityProfileID: draft.selectedIdentityProfileID,
            password: draft.password.isEmpty ? nil : draft.password,
            saslUsername: draft.saslUsername.isEmpty ? nil : draft.saslUsername,
            saslPassword: draft.saslPassword.isEmpty ? nil : draft.saslPassword,
            requestedCapabilities: draft.requestedCapabilities,
            autoJoinChannels: draft.autoJoinChannels,
            autoConnect: draft.autoConnect
        )
        let persistedConfiguration = configuration.removingStoredCredentials()
        credentialStore.save(
            NetworkCredentials(
                serverPassword: draft.password.isEmpty ? nil : draft.password,
                saslPassword: draft.saslPassword.isEmpty ? nil : draft.saslPassword
            ),
            for: networkID
        )

        let address = "\(draft.host):\(draft.port)"
        if let networkID = draft.networkID,
           let index = networks.firstIndex(where: { $0.id == networkID }) {
            networks[index].name = draft.name
            networks[index].serverAddress = address
            networks[index].serverConfiguration = persistedConfiguration
            networks[index].capabilityProfile = IRCCapabilityProfile(requested: persistedConfiguration.requestedCapabilities)
        } else {
            let network = IRCNetwork(
                id: networkID,
                name: draft.name,
                serverAddress: address,
                serverConfiguration: persistedConfiguration,
                capabilityProfile: IRCCapabilityProfile(requested: persistedConfiguration.requestedCapabilities),
                connectionState: .disconnected,
                buffers: [Self.statusChannel()]
            )
            networks.append(network)
            selection = BufferSelection(networkID: network.id, bufferID: network.buffers[0].id)
        }
    }

    func connectSelectedNetwork() {
        guard let network = selectedNetwork else {
            return
        }

        connect(networkID: network.id)
    }

    private func connectAutoConnectNetworks() {
        for network in networks where network.serverConfiguration?.autoConnect == true {
            connect(networkID: network.id)
        }
    }

    func disconnectSelectedNetwork() {
        guard let network = selectedNetwork else {
            return
        }

        disconnect(networkID: network.id)
    }

    func connect(networkID: IRCNetwork.ID) {
        guard let network = networks.first(where: { $0.id == networkID }) else {
            return
        }

        guard let storedConfiguration = network.serverConfiguration else {
            presentServerSettings(for: network)
            return
        }

        if sessions[networkID] != nil {
            return
        }

        let configuration = credentialStore.configurationByHydratingCredentials(storedConfiguration, networkID: networkID)
        let session = IRCSession(configuration: configuration)
        sessions[networkID] = session
        updateConnectionState(networkID: networkID, state: .connecting)
        appendServerMessage("Connecting to \(configuration.host):\(configuration.port)...", networkID: networkID)

        sessionTasks[networkID] = Task { [weak self, session] in
            for await event in session.events {
                await MainActor.run {
                    self?.handleSessionEvent(event, networkID: networkID)
                }
            }
        }

        Task { [weak self, session] in
            do {
                try await session.connect()
            } catch {
                await MainActor.run {
                    self?.handleSessionEvent(.stateChanged(.failed(String(describing: error))), networkID: networkID)
                }
            }
        }
    }

    func disconnect(networkID: IRCNetwork.ID) {
        guard let session = sessions[networkID] else {
            updateConnectionState(networkID: networkID, state: .disconnected)
            return
        }

        Task { [weak self, session] in
            await session.disconnect()
            await MainActor.run {
                self?.sessionTasks[networkID]?.cancel()
                self?.sessionTasks[networkID] = nil
                self?.sessions[networkID] = nil
                self?.updateConnectionState(networkID: networkID, state: .disconnected)
                self?.appendServerMessage("Disconnected.", networkID: networkID)
            }
        }
    }

    func sendDraft(_ text: String) {
        sendDraft(text, networkID: selection.networkID, bufferID: selection.bufferID)
    }

    func sendDraft(_ text: String, networkID: IRCNetwork.ID, bufferID: IRCBuffer.ID?) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return
        }

        if trimmed.hasPrefix("/") {
            sendCommand(trimmed)
            return
        }

        let targetBufferID = bufferID
        guard
            let network = networks.first(where: { $0.id == networkID }),
            let targetBufferID,
            let buffer = network.buffers.first(where: { $0.id == targetBufferID }),
            let session = sessions[network.id]
        else {
            appendMessage(IRCMessage(kind: .serverNotice, sender: "local", body: "Not connected.", timestamp: Date()), networkID: networkID, bufferID: targetBufferID)
            return
        }

        let placeholderTags: [String: String?] = ["+\(clientMessageIDTag)": makeClientMessageID()]
        var outbound: [RawIRCMessage] = []
        for chunk in IRCMessageSplitter.trailingChunks(
            command: "PRIVMSG",
            parameters: [buffer.name],
            tags: placeholderTags,
            text: text
        ) {
            let clientMessageID = appendLocalMessage(kind: .privmsg, body: chunk, target: buffer.name, network: network)
            outbound.append(
                RawIRCMessage(
                    tags: ["+\(clientMessageIDTag)": clientMessageID],
                    command: IRCCommand("PRIVMSG"),
                    parameters: [buffer.name],
                    trailing: chunk
                )
            )
        }
        Task { [session] in
            for message in outbound {
                try? await session.sendQueued(message)
            }
        }
    }

    private func sendCommand(_ text: String) {
        let body = String(text.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
        let parsed = parseCommandBody(body)
        guard let command = parsed.command else {
            return
        }

        let normalizedCommand = command.lowercased()
        if normalizedCommand == "alias" {
            defineAlias(parsed.arguments)
            return
        }
        if let template = commandAliases[normalizedCommand] {
            sendCommand("/" + expandAlias(template: template, arguments: parsed.arguments))
            return
        }

        guard let network = selectedNetwork, let session = sessions[network.id] else {
            append(IRCMessage(kind: .serverNotice, sender: "local", body: "Not connected.", timestamp: Date()))
            return
        }

        switch normalizedCommand {
        case "join", "j":
            join(parsed.arguments, network: network, session: session)
        case "part", "leave":
            part(parsed.arguments, network: network, session: session)
        case "msg", "privmsg":
            privateMessage(parsed.arguments, network: network, session: session)
        case "notice":
            notice(parsed.arguments, network: network, session: session)
        case "query", "q":
            query(parsed.arguments, network: network)
        case "me", "action":
            action(parsed.arguments, network: network, session: session)
        case "nick":
            nick(parsed.arguments, network: network, session: session)
        case "topic":
            topic(parsed.arguments, network: network, session: session)
        case "whois", "w":
            whois(parsed.arguments, network: network)
        case "mode":
            mode(parsed.arguments, network: network, session: session)
        case "op":
            memberMode(parsed.arguments, mode: .operatorUser, enabled: true, network: network, session: session)
        case "deop":
            memberMode(parsed.arguments, mode: .operatorUser, enabled: false, network: network, session: session)
        case "voice":
            memberMode(parsed.arguments, mode: .voiced, enabled: true, network: network, session: session)
        case "devoice":
            memberMode(parsed.arguments, mode: .voiced, enabled: false, network: network, session: session)
        case "kick":
            kick(parsed.arguments, network: network, session: session)
        case "invite":
            invite(parsed.arguments, network: network, session: session)
        case "quote", "raw":
            quote(parsed.arguments, session: session)
        default:
            quote(body, session: session)
        }
    }

    private func defineAlias(_ arguments: String) {
        let parsed = parseCommandBody(arguments)
        guard let alias = parsed.command?.lowercased() else {
            append(IRCMessage(kind: .serverNotice, sender: "local", body: "Usage: /alias <cmd> <raw command template>", timestamp: Date()))
            return
        }

        let template = parsed.arguments.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !template.isEmpty else {
            commandAliases.removeValue(forKey: alias)
            append(IRCMessage(kind: .serverNotice, sender: "local", body: "Removed alias /\(alias).", timestamp: Date()))
            return
        }

        commandAliases[alias] = template
        append(IRCMessage(kind: .serverNotice, sender: "local", body: "Alias /\(alias) -> \(template)", timestamp: Date()))
    }

    private func expandAlias(template: String, arguments: String) -> String {
        if template.contains("$*") {
            return template.replacingOccurrences(of: "$*", with: arguments)
        }
        if template.contains("{args}") {
            return template.replacingOccurrences(of: "{args}", with: arguments)
        }

        guard !arguments.isEmpty else {
            return template
        }

        if template.hasSuffix(":") {
            return template + arguments
        }

        return "\(template) \(arguments)"
    }

    private func join(_ arguments: String, network: IRCNetwork, session: IRCSession) {
        let parsed = parseCommandBody(arguments)
        guard let rawChannel = parsed.command else {
            appendUsage("/join <channel> [key]")
            return
        }

        let channel = normalizedChannelName(rawChannel)
        ensureChannel(named: channel, networkID: network.id)
        selectChannel(named: channel, networkID: network.id)

        let key = parsed.arguments.trimmingCharacters(in: .whitespacesAndNewlines)
        let parameters = key.isEmpty ? [channel] : [channel, key]
        Task { [session] in
            try? await session.sendCommand("JOIN", parameters: parameters)
        }
    }

    private func autoJoinConfiguredChannels(networkID: IRCNetwork.ID) {
        guard
            let network = networks.first(where: { $0.id == networkID }),
            let session = sessions[networkID],
            let channels = network.serverConfiguration?.autoJoinChannels,
            !channels.isEmpty
        else {
            return
        }

        let normalizedChannels = channels.map(normalizedChannelName)
        normalizedChannels.forEach { channel in
            ensureChannel(named: channel, networkID: networkID)
        }
        appendServerMessage("Auto-joining \(normalizedChannels.joined(separator: ", "))...", networkID: networkID)

        Task { [session, normalizedChannels] in
            for channel in normalizedChannels {
                try? await session.sendCommand("JOIN", parameters: [channel])
            }
        }
    }

    private func part(_ arguments: String, network: IRCNetwork, session: IRCSession) {
        let parsed = parseCommandBody(arguments)
        let channel = parsed.command.map(normalizedChannelName) ?? selectedIRCBufferName
        guard let channel else {
            appendUsage("/part [channel] [reason]")
            return
        }

        let reason = parsed.command == nil ? arguments : parsed.arguments
        Task { [session] in
            try? await session.sendCommand(
                "PART",
                parameters: [channel],
                trailing: reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : reason
            )
        }
    }

    private func privateMessage(_ arguments: String, network: IRCNetwork, session: IRCSession) {
        let parsed = parseCommandBody(arguments)
        guard let target = parsed.command, !parsed.arguments.isEmpty else {
            appendUsage("/msg <target> <message>")
            return
        }

        let placeholderTags: [String: String?] = ["+\(clientMessageIDTag)": makeClientMessageID()]
        var outbound: [RawIRCMessage] = []
        for chunk in IRCMessageSplitter.trailingChunks(
            command: "PRIVMSG",
            parameters: [target],
            tags: placeholderTags,
            text: parsed.arguments
        ) {
            let clientMessageID = appendLocalMessage(kind: .privmsg, body: chunk, target: target, network: network)
            outbound.append(
                RawIRCMessage(
                    tags: ["+\(clientMessageIDTag)": clientMessageID],
                    command: IRCCommand("PRIVMSG"),
                    parameters: [target],
                    trailing: chunk
                )
            )
        }
        Task { [session] in
            for message in outbound {
                try? await session.sendQueued(message)
            }
        }
    }

    private func notice(_ arguments: String, network: IRCNetwork, session: IRCSession) {
        let parsed = parseCommandBody(arguments)
        guard let target = parsed.command, !parsed.arguments.isEmpty else {
            appendUsage("/notice <target> <message>")
            return
        }

        let placeholderTags: [String: String?] = ["+\(clientMessageIDTag)": makeClientMessageID()]
        var outbound: [RawIRCMessage] = []
        for chunk in IRCMessageSplitter.trailingChunks(
            command: "NOTICE",
            parameters: [target],
            tags: placeholderTags,
            text: parsed.arguments
        ) {
            let clientMessageID = appendLocalMessage(kind: .notice, body: chunk, target: target, network: network)
            outbound.append(
                RawIRCMessage(
                    tags: ["+\(clientMessageIDTag)": clientMessageID],
                    command: IRCCommand("NOTICE"),
                    parameters: [target],
                    trailing: chunk
                )
            )
        }
        Task { [session] in
            for message in outbound {
                try? await session.sendQueued(message)
            }
        }
    }

    private func query(_ arguments: String, network: IRCNetwork) {
        let parsed = parseCommandBody(arguments)
        guard let target = parsed.command else {
            appendUsage("/query <nick> [message]")
            return
        }

        ensureBuffer(named: target, kind: .query, networkID: network.id)
        selectChannel(named: target, networkID: network.id)

        if !parsed.arguments.isEmpty, let session = sessions[network.id] {
            privateMessage("\(target) \(parsed.arguments)", network: network, session: session)
        }
    }

    private func action(_ arguments: String, network: IRCNetwork, session: IRCSession) {
        guard let target = selectedIRCBufferName, !arguments.isEmpty else {
            appendUsage("/me <action>")
            return
        }

        let placeholderTags: [String: String?] = ["+\(clientMessageIDTag)": makeClientMessageID()]
        var outbound: [RawIRCMessage] = []
        for chunk in IRCMessageSplitter.trailingChunks(
            command: "PRIVMSG",
            parameters: [target],
            tags: placeholderTags,
            text: arguments,
            wrappingPrefix: "\u{1}ACTION ",
            wrappingSuffix: "\u{1}"
        ) {
            let clientMessageID = appendLocalMessage(kind: .action, body: chunk, target: target, network: network)
            outbound.append(
                RawIRCMessage(
                    tags: ["+\(clientMessageIDTag)": clientMessageID],
                    command: IRCCommand("PRIVMSG"),
                    parameters: [target],
                    trailing: IRCCTCPMessage(command: "ACTION", parameters: chunk).encoded
                )
            )
        }
        Task { [session] in
            for message in outbound {
                try? await session.sendQueued(message)
            }
        }
    }

    private func nick(_ arguments: String, network: IRCNetwork, session: IRCSession) {
        let parsed = parseCommandBody(arguments)
        guard let nickname = parsed.command else {
            appendUsage("/nick <nickname>")
            return
        }

        if let networkIndex = networks.firstIndex(where: { $0.id == network.id }),
           var configuration = networks[networkIndex].serverConfiguration {
            configuration.nickname = nickname
            networks[networkIndex].serverConfiguration = configuration
        }

        Task { [session] in
            try? await session.sendCommand("NICK", parameters: [nickname])
        }
    }

    private func whois(_ arguments: String, network: IRCNetwork) {
        let parsed = parseCommandBody(arguments)
        guard let nick = parsed.command else {
            appendUsage("/whois <nick>")
            return
        }

        requestWhois(for: nick, networkID: network.id)
    }

    private func mode(_ arguments: String, network: IRCNetwork, session: IRCSession) {
        let tokens = arguments.split(separator: " ").map(String.init)
        guard !tokens.isEmpty else {
            appendUsage("/mode [channel] <modes> [arguments]")
            return
        }

        let channel: String
        let modeIndex: Int
        if isChannelName(tokens[0]) {
            channel = normalizedChannelName(tokens[0])
            modeIndex = 1
        } else if let selectedChannel = selectedChannelName(networkID: network.id) {
            channel = selectedChannel
            modeIndex = 0
        } else {
            appendUsage("/mode [channel] <modes> [arguments]")
            return
        }

        guard tokens.indices.contains(modeIndex) else {
            sendModeQuery(channel: channel, session: session)
            return
        }

        sendModeChange(
            channel: channel,
            mode: tokens[modeIndex],
            arguments: Array(tokens.dropFirst(modeIndex + 1)),
            networkID: network.id,
            session: session
        )
    }

    private func memberMode(_ arguments: String, mode: MemberMode, enabled: Bool, network: IRCNetwork, session: IRCSession) {
        guard let modeCharacter = mode.modeCharacter else {
            return
        }

        let parsed = parseCommandBody(arguments)
        guard let first = parsed.command else {
            appendUsage(enabled ? "/op [channel] <nick>" : "/deop [channel] <nick>")
            return
        }

        let channel: String
        let nick: String
        if isChannelName(first) {
            channel = normalizedChannelName(first)
            guard let targetNick = parseCommandBody(parsed.arguments).command else {
                appendUsage("/\(enabled ? "" : "de")\(mode.commandName) [channel] <nick>")
                return
            }
            nick = targetNick
        } else {
            guard let selectedChannel = selectedChannelName(networkID: network.id) else {
                appendUsage("/\(enabled ? "" : "de")\(mode.commandName) [channel] <nick>")
                return
            }
            channel = selectedChannel
            nick = first
        }

        sendModeChange(
            channel: channel,
            mode: "\(enabled ? "+" : "-")\(modeCharacter)",
            arguments: [nick],
            networkID: network.id,
            session: session
        )
    }

    private func kick(_ arguments: String, network: IRCNetwork, session: IRCSession) {
        let parsed = parseCommandBody(arguments)
        guard let first = parsed.command else {
            appendUsage("/kick [channel] <nick> [reason]")
            return
        }

        let channel: String
        let nick: String
        let reason: String
        if isChannelName(first) {
            channel = normalizedChannelName(first)
            let remainder = parseCommandBody(parsed.arguments)
            guard let targetNick = remainder.command else {
                appendUsage("/kick [channel] <nick> [reason]")
                return
            }
            nick = targetNick
            reason = remainder.arguments
        } else {
            guard let selectedChannel = selectedChannelName(networkID: network.id) else {
                appendUsage("/kick [channel] <nick> [reason]")
                return
            }
            channel = selectedChannel
            nick = first
            reason = parsed.arguments
        }

        sendKick(channel: channel, nick: nick, reason: reason, networkID: network.id, session: session)
    }

    private func invite(_ arguments: String, network: IRCNetwork, session: IRCSession) {
        let parsed = parseCommandBody(arguments)
        guard let nick = parsed.command else {
            appendUsage("/invite <nick> [channel]")
            return
        }

        let channel = parseCommandBody(parsed.arguments).command.map(normalizedChannelName)
            ?? selectedChannelName(networkID: network.id)
        guard let channel else {
            appendUsage("/invite <nick> [channel]")
            return
        }

        appendServerMessage("Inviting \(nick) to \(channel)...", networkID: network.id)
        Task { [session] in
            try? await session.sendCommand("INVITE", parameters: [nick, channel])
        }
    }

    private func sendModeQuery(channel: String, session: IRCSession) {
        Task { [session] in
            try? await session.sendCommand("MODE", parameters: [channel])
        }
    }

    private func sendModeChange(channel: String, mode: String, arguments: [String], networkID: IRCNetwork.ID, session: IRCSession) {
        appendServerMessage("Setting mode \(mode) \(arguments.joined(separator: " ")) on \(channel)...", networkID: networkID)
        Task { [session] in
            try? await session.sendCommand("MODE", parameters: [channel, mode] + arguments)
        }
    }

    private func sendKick(channel: String, nick: String, reason: String, networkID: IRCNetwork.ID, session: IRCSession) {
        let trimmedReason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        appendServerMessage("Kicking \(nick) from \(channel)...", networkID: networkID)
        Task { [session] in
            try? await session.sendCommand(
                "KICK",
                parameters: [channel, nick],
                trailing: trimmedReason.isEmpty ? nil : trimmedReason
            )
        }
    }

    private func topic(_ arguments: String, network: IRCNetwork, session: IRCSession) {
        let parsed = parseCommandBody(arguments)
        guard let first = parsed.command else {
            guard let channel = selectedChannelName else {
                appendUsage("/topic [channel] [new topic]")
                return
            }
            sendTopicRequest(channel: channel, session: session)
            return
        }

        if isChannelName(first) {
            let channel = normalizedChannelName(first)
            let newTopic = parsed.arguments.trimmingCharacters(in: .whitespacesAndNewlines)
            if newTopic.isEmpty {
                sendTopicRequest(channel: channel, session: session)
            } else {
                sendTopicUpdate(channel: channel, topic: newTopic, networkID: network.id, session: session)
            }
            return
        }

        guard let channel = selectedChannelName else {
            appendUsage("/topic [channel] [new topic]")
            return
        }

        sendTopicUpdate(
            channel: channel,
            topic: arguments.trimmingCharacters(in: .whitespacesAndNewlines),
            networkID: network.id,
            session: session
        )
    }

    func setTopic(_ topic: String, networkID: IRCNetwork.ID, bufferID: IRCBuffer.ID) {
        guard
            let network = networks.first(where: { $0.id == networkID }),
            let buffer = buffer(networkID: networkID, bufferID: bufferID),
            buffer.kind == .channel,
            let session = sessions[network.id]
        else {
            appendServerMessage("Not connected.", networkID: networkID)
            return
        }

        sendTopicUpdate(
            channel: buffer.name,
            topic: topic.trimmingCharacters(in: .whitespacesAndNewlines),
            networkID: networkID,
            session: session
        )
    }

    func applyChannelModeChanges(_ changes: [ChannelModeChange], networkID: IRCNetwork.ID, bufferID: IRCBuffer.ID) {
        guard
            let network = networks.first(where: { $0.id == networkID }),
            let buffer = buffer(networkID: networkID, bufferID: bufferID),
            buffer.kind == .channel,
            let session = sessions[network.id]
        else {
            appendServerMessage("Not connected.", networkID: networkID)
            return
        }

        let normalizedChanges = changes.filter { !$0.mode.isEmpty }
        guard !normalizedChanges.isEmpty else {
            return
        }

        for change in normalizedChanges {
            let sign = change.isEnabled ? "+" : "-"
            sendModeChange(
                channel: buffer.name,
                mode: "\(sign)\(change.mode)",
                arguments: change.argument.map { [$0] } ?? [],
                networkID: networkID,
                session: session
            )
        }
    }

    private func sendTopicRequest(channel: String, session: IRCSession) {
        Task { [session] in
            try? await session.sendCommand("TOPIC", parameters: [channel])
        }
    }

    private func sendTopicUpdate(channel: String, topic: String, networkID: IRCNetwork.ID, session: IRCSession) {
        updateTopic(channelName: channel, topic: topic, networkID: networkID)
        appendMessage(
            IRCMessage(kind: .serverNotice, sender: "topic", body: "Topic for \(channel) set to: \(topicDisplay(topic))", timestamp: Date()),
            networkID: networkID,
            bufferName: channel
        )

        Task { [session] in
            try? await session.sendCommand("TOPIC", parameters: [channel], trailing: topic)
        }
    }

    private func quote(_ arguments: String, session: IRCSession) {
        let line = arguments.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else {
            appendUsage("/quote <raw server command>")
            return
        }

        Task { [session] in
            try? await session.sendRaw(line)
        }
    }

    @discardableResult
    private func appendLocalMessage(kind: IRCMessageKind, body: String, target: String, network: IRCNetwork) -> String {
        let nick = network.serverConfiguration?.nickname ?? "me"
        let buffer = isChannelName(target) ? normalizedChannelName(target) : target
        let clientMessageID = makeClientMessageID()
        ensureBuffer(named: buffer, kind: bufferKind(forBufferName: buffer), networkID: network.id)
        appendMessage(
            IRCMessage(
                kind: kind,
                sender: nick,
                body: body,
                timestamp: Date(),
                clientOnlyTags: [clientMessageIDTag: clientMessageID]
            ),
            networkID: network.id,
            bufferName: buffer
        )
        return clientMessageID
    }

    private func appendUsage(_ usage: String) {
        append(IRCMessage(kind: .serverNotice, sender: "local", body: "Usage: \(usage)", timestamp: Date()))
    }

    private func normalizeSelection() {
        guard !networks.isEmpty else {
            networks = IRCNetwork.sampleData
            return
        }

        if let network = networks.first(where: { $0.id == selection.networkID }),
           network.buffers.contains(where: { $0.id == selection.bufferID }) {
            return
        }

        let network = networks[0]
        selection = BufferSelection(networkID: network.id, bufferID: network.buffers.first?.id)
    }

    private func pruneDetachedBuffers() {
        workspaceLayout.detachedBuffers.removeAll { buffer(for: $0) == nil }
    }

    private func persistWorkspace() {
        guard didFinishInitializing, isWorkspacePersistenceEnabled else {
            return
        }
        try? workspaceStore.save(workspaceSnapshot())
    }

    private func migratePersistedCredentialsToKeychainIfNeeded() {
        guard isWorkspacePersistenceEnabled else {
            return
        }

        var didMigrate = false
        for networkIndex in networks.indices {
            guard let configuration = networks[networkIndex].serverConfiguration,
                  configuration.password != nil || configuration.saslPassword != nil
            else {
                continue
            }

            credentialStore.save(
                NetworkCredentials(
                    serverPassword: configuration.password,
                    saslPassword: configuration.saslPassword
                ),
                for: networks[networkIndex].id
            )
            networks[networkIndex].serverConfiguration = configuration.removingStoredCredentials()
            didMigrate = true
        }

        if didMigrate {
            persistWorkspace()
        }
    }

    private func handleSessionEvent(_ event: IRCSessionEvent, networkID: IRCNetwork.ID) {
        switch event {
        case .stateChanged(let state):
            handleSessionState(state, networkID: networkID)
        case .message(let message):
            routeRawMessage(message, networkID: networkID)
        case .parseError(let line, let reason):
            appendServerMessage("Parse error: \(reason) in \(line)", networkID: networkID)
        case .outbound(let line):
            appendServerMessage(">> \(redactedOutboundLine(line))", networkID: networkID)
        case .capabilitiesUpdated(let profile):
            updateCapabilityProfile(networkID: networkID, profile: profile)
        }
    }

    private func handleSessionState(_ state: IRCSessionState, networkID: IRCNetwork.ID) {
        switch state {
        case .idle:
            updateConnectionState(networkID: networkID, state: .disconnected)
        case .connecting:
            updateConnectionState(networkID: networkID, state: .connecting)
        case .connected:
            updateConnectionState(networkID: networkID, state: .connected)
            appendServerMessage("Connected. Registering...", networkID: networkID)
        case .registered:
            updateConnectionState(networkID: networkID, state: .connected)
            appendServerMessage("Registration complete.", networkID: networkID)
            autoJoinConfiguredChannels(networkID: networkID)
        case .waitingToReconnect(let seconds):
            updateConnectionState(networkID: networkID, state: .connecting)
            appendServerMessage("Reconnecting in \(Int(seconds))s...", networkID: networkID)
        case .disconnected:
            updateConnectionState(networkID: networkID, state: .disconnected)
            clearTransientChannelState(networkID: networkID)
        case .failed(let reason):
            updateConnectionState(networkID: networkID, state: .disconnected)
            clearTransientChannelState(networkID: networkID)
            appendServerMessage("Connection failed: \(reason)", networkID: networkID)
        }
    }

    private func routeRawMessage(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        switch raw.command {
        case .named("PRIVMSG"):
            routeChannelMessage(raw, kind: messageKind(forPrivmsgBody: raw.trailing), networkID: networkID)
        case .named("NOTICE"):
            routeChannelMessage(raw, kind: .notice, networkID: networkID)
        case .named("INVITE"):
            routeInvite(raw, networkID: networkID)
        case .named("JOIN"):
            routeJoin(raw, networkID: networkID)
        case .named("PART"):
            routePart(raw, networkID: networkID)
        case .named("QUIT"):
            routeQuit(raw, networkID: networkID)
        case .named("KICK"):
            routeKick(raw, networkID: networkID)
        case .named("NICK"):
            routeNickChange(raw, networkID: networkID)
        case .named("MODE"):
            routeMode(raw, networkID: networkID)
        case .named("TOPIC"):
            routeTopic(raw, networkID: networkID)
        case .named("CHGHOST"):
            routeHostChange(raw, networkID: networkID)
        case .named("AWAY"):
            routeAway(raw, networkID: networkID)
        case .named("ACCOUNT"):
            routeAccount(raw, networkID: networkID)
        case .named("SETNAME"):
            routeSetName(raw, networkID: networkID)
        case .named("BATCH"):
            routeBatch(raw, networkID: networkID)
        case .named("ERROR"):
            appendServerMessage(raw.trailing ?? raw.parameters.joined(separator: " "), networkID: networkID)
        case .named("FAIL"), .named("WARN"), .named("NOTE"):
            appendServerMessage(standardReplyLine(from: raw), networkID: networkID)
        case .named("CAP"):
            appendServerMessage(capabilityLine(from: raw), networkID: networkID)
        case .numeric:
            routeNumeric(raw, networkID: networkID)
        default:
            appendServerMessage(serverLine(from: raw), networkID: networkID)
        }
    }

    private func routeNumeric(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        switch raw.command {
        case .numeric(5):
            updateISupport(from: raw, networkID: networkID)
            appendServerMessage(serverLine(from: raw), networkID: networkID)
        case .numeric(321):
            channelLists[networkID] = ChannelListState(isLoading: true, channels: [])
            appendServerMessage("Channel list started.", networkID: networkID)
        case .numeric(322):
            routeListEntry(raw, networkID: networkID)
        case .numeric(323):
            if channelLists[networkID] == nil {
                channelLists[networkID] = ChannelListState()
            }
            channelLists[networkID]?.isLoading = false
            appendServerMessage("Channel list complete.", networkID: networkID)
        case .numeric(432), .numeric(433), .numeric(436), .numeric(437):
            let network = networks.first { $0.id == networkID }
            let attemptedNick = raw.parameters.dropFirst().first ?? network?.serverConfiguration?.nickname ?? "unknown"
            let reason = raw.trailing ?? "Nickname is unavailable."
            appendServerMessage("Nickname issue for \(attemptedNick): \(reason). Try /nick <newnick>.", networkID: networkID)
        case .numeric(301):
            routeWhoisAway(raw, networkID: networkID)
        case .numeric(307), .numeric(310), .numeric(320), .numeric(335), .numeric(379):
            routeWhoisStatus(raw, networkID: networkID)
        case .numeric(311):
            routeWhoisUser(raw, networkID: networkID)
        case .numeric(312):
            routeWhoisServer(raw, networkID: networkID)
        case .numeric(313):
            routeWhoisOperator(raw, networkID: networkID)
        case .numeric(317):
            routeWhoisIdle(raw, networkID: networkID)
        case .numeric(318):
            routeWhoisEnd(raw, networkID: networkID)
        case .numeric(319):
            routeWhoisChannels(raw, networkID: networkID)
        case .numeric(330):
            routeWhoisAccount(raw, networkID: networkID)
        case .numeric(338), .numeric(378):
            routeWhoisHost(raw, networkID: networkID)
        case .numeric(671):
            routeWhoisSecure(raw, networkID: networkID)
        case .numeric(332):
            updateTopic(from: raw, networkID: networkID)
            appendServerMessage(serverLine(from: raw), networkID: networkID)
        case .numeric(331):
            clearTopic(from: raw, networkID: networkID)
            appendServerMessage(serverLine(from: raw), networkID: networkID)
        case .numeric(333):
            appendTopicMetadata(from: raw, networkID: networkID)
        case .numeric(353):
            updateNames(from: raw, networkID: networkID)
        case .numeric(366):
            appendServerMessage(serverLine(from: raw), networkID: networkID)
        default:
            appendServerMessage(serverLine(from: raw), networkID: networkID)
        }
    }

    private func routeChannelMessage(_ raw: RawIRCMessage, kind: IRCMessageKind, networkID: IRCNetwork.ID) {
        guard let target = raw.parameters.first else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        let sender = raw.prefix?.nick ?? raw.prefix?.rawValue ?? "server"
        if let ctcp = IRCCTCPMessage.parse(raw.trailing ?? ""), ctcp.command != "ACTION" {
            routeCTCP(ctcp, raw: raw, sender: sender, target: target, networkID: networkID)
            return
        }
        let body = displayBody(raw.trailing ?? "", kind: kind)
        let message = IRCMessage(
            kind: kind,
            sender: sender,
            body: body,
            timestamp: timestamp(from: raw) ?? Date(),
            account: raw.tags["account"] ?? nil,
            tags: raw.tags,
            batch: batchReference(from: raw, networkID: networkID),
            label: raw.tags["label"] ?? nil
        )

        if isChannelName(target, networkID: networkID) {
            ensureBuffer(named: target, kind: .channel, networkID: networkID)
            appendMessage(message, networkID: networkID, bufferName: target)
        } else {
            ensureBuffer(named: sender, kind: .query, networkID: networkID)
            appendMessage(message, networkID: networkID, bufferName: sender)
        }
    }

    private func routeListEntry(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        guard raw.parameters.count >= 3 else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        let channelName = raw.parameters[1]
        let visibleUsers = Int(raw.parameters[2]) ?? 0
        let topic = raw.trailing ?? ""
        var state = channelLists[networkID] ?? ChannelListState(isLoading: true, channels: [])
        state.upsert(ChannelListEntry(name: channelName, visibleUsers: visibleUsers, topic: topic))
        channelLists[networkID] = state
    }

    private func routeCTCP(
        _ ctcp: IRCCTCPMessage,
        raw: RawIRCMessage,
        sender: String,
        target: String,
        networkID: IRCNetwork.ID
    ) {
        let isReply = raw.command == .named("NOTICE")
        let detail = [ctcp.command, ctcp.parameters].compactMap { $0 }.joined(separator: " ")
        let bufferName = isChannelName(target, networkID: networkID) ? target : sender
        appendMessage(
            IRCMessage(
                kind: .notice,
                sender: "CTCP",
                body: "\(isReply ? "Reply from" : "Request from") \(sender): \(detail)",
                timestamp: timestamp(from: raw) ?? Date()
            ),
            networkID: networkID,
            bufferName: bufferName
        )

        guard !isReply, let session = sessions[networkID] else {
            return
        }

        let reply: String?
        switch ctcp.command {
        case "PING":
            reply = ctcp.parameters
        case "VERSION":
            reply = "Flume 0.1 (macOS/iPadOS)"
        case "TIME":
            reply = Date.now.formatted(date: .complete, time: .complete)
        case "CLIENTINFO":
            reply = "ACTION CLIENTINFO PING TIME VERSION"
        default:
            return
        }

        Task { [session] in
            try? await session.sendQueued(
                RawIRCMessage(
                    command: IRCCommand("NOTICE"),
                    parameters: [sender],
                    trailing: IRCCTCPMessage(command: ctcp.command, parameters: reply).encoded
                )
            )
        }
    }

    private func routeInvite(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        let sender = raw.prefix?.nick ?? raw.prefix?.rawValue ?? "server"
        let channel = raw.trailing ?? raw.parameters.dropFirst().first ?? "unknown"
        let bufferID = ensureStatusChannel(networkID: networkID)
        appendMessage(
            IRCMessage(
                kind: .invite,
                sender: sender,
                body: "\(sender) invited you to \(channel)",
                timestamp: timestamp(from: raw) ?? Date(),
                clientOnlyTags: [
                    "flume/invite-channel": channel,
                    "flume/invite-sender": sender
                ]
            ),
            networkID: networkID,
            bufferID: bufferID
        )
    }

    private func routeJoin(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        let nick = raw.prefix?.nick ?? raw.prefix?.rawValue ?? "server"
        let channelName = raw.parameters.first ?? raw.trailing ?? ""
        guard !channelName.isEmpty else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        ensureChannel(named: channelName, networkID: networkID)
        if isOwnNickname(nick, networkID: networkID) {
            updateJoinedState(channelName: channelName, isJoined: true, networkID: networkID)
        }
        let account = normalizedAccount(raw.parameters.dropFirst().first)
        let realName = raw.trailing ?? raw.parameters.dropFirst(2).first
        upsertMember(
            ChannelMember(
                nick: nick,
                mode: .normal,
                user: raw.prefix?.user,
                host: raw.prefix?.host,
                account: account,
                realName: realName
            ),
            channelName: channelName,
            networkID: networkID
        )
        appendMessage(IRCMessage(kind: .join, sender: nick, body: "\(nick) joined \(channelName)", timestamp: timestamp(from: raw) ?? Date()), networkID: networkID, bufferName: channelName)
    }

    private func routePart(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        let nick = raw.prefix?.nick ?? raw.prefix?.rawValue ?? "server"
        let channelName = raw.parameters.first ?? ""
        guard !channelName.isEmpty else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        removeMember(nick: nick, channelName: channelName, networkID: networkID)
        if isOwnNickname(nick, networkID: networkID) {
            updateJoinedState(channelName: channelName, isJoined: false, networkID: networkID)
        }
        let reason = raw.trailing.map { " (\($0))" } ?? ""
        appendMessage(IRCMessage(kind: .part, sender: nick, body: "\(nick) left \(channelName)\(reason)", timestamp: timestamp(from: raw) ?? Date()), networkID: networkID, bufferName: channelName)
    }

    private func routeQuit(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        guard let nick = raw.prefix?.nick else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        let reason = raw.trailing.map { " (\($0))" } ?? ""
        for channelName in removeMemberFromAllChannels(nick: nick, networkID: networkID) {
            appendMessage(IRCMessage(kind: .quit, sender: nick, body: "\(nick) quit\(reason)", timestamp: timestamp(from: raw) ?? Date()), networkID: networkID, bufferName: channelName)
        }
    }

    private func routeKick(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        guard raw.parameters.count >= 2 else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        let channelName = raw.parameters[0]
        let target = raw.parameters[1]
        let kicker = raw.prefix?.nick ?? raw.prefix?.rawValue ?? "server"
        removeMember(nick: target, channelName: channelName, networkID: networkID)
        if isOwnNickname(target, networkID: networkID) {
            updateJoinedState(channelName: channelName, isJoined: false, networkID: networkID)
        }
        let reason = raw.trailing.map { " (\($0))" } ?? ""
        appendMessage(
            IRCMessage(kind: .serverNotice, sender: "kick", body: "\(target) was kicked by \(kicker)\(reason)", timestamp: timestamp(from: raw) ?? Date()),
            networkID: networkID,
            bufferName: channelName
        )
    }

    private func routeNickChange(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        guard let oldNick = raw.prefix?.nick else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        let newNick = raw.trailing ?? raw.parameters.first ?? ""
        guard !newNick.isEmpty else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        for channelName in renameMember(oldNick: oldNick, newNick: newNick, networkID: networkID) {
            appendMessage(IRCMessage(kind: .serverNotice, sender: "nick", body: "\(oldNick) is now \(newNick)", timestamp: timestamp(from: raw) ?? Date()), networkID: networkID, bufferName: channelName)
        }
        if isOwnNickname(oldNick, networkID: networkID) {
            updateOwnNickname(newNick, networkID: networkID)
        }
    }

    private func routeMode(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        guard let channelName = raw.parameters.first,
              isChannelName(channelName, networkID: networkID),
              raw.parameters.count >= 3 else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        applyMemberModes(raw.parameters.dropFirst(), channelName: channelName, networkID: networkID)
        appendMessage(IRCMessage(kind: .serverNotice, sender: "mode", body: serverLine(from: raw), timestamp: timestamp(from: raw) ?? Date()), networkID: networkID, bufferName: channelName)
    }

    private func routeTopic(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        let channelName = raw.parameters.first ?? ""
        guard !channelName.isEmpty else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        let setter = raw.prefix?.nick ?? raw.prefix?.rawValue ?? "server"
        let topic = raw.trailing ?? ""
        updateTopic(channelName: channelName, topic: topic, networkID: networkID)
        appendMessage(
            IRCMessage(kind: .serverNotice, sender: "topic", body: "\(setter) changed the topic to: \(topicDisplay(topic))", timestamp: timestamp(from: raw) ?? Date()),
            networkID: networkID,
            bufferName: channelName
        )
    }

    private func routeHostChange(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        guard let nick = raw.prefix?.nick, raw.parameters.count >= 2 else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        let user = raw.parameters[0]
        let host = raw.parameters[1]
        let affectedChannels = updateMemberIdentity(nick: nick, user: user, host: host, account: .unchanged, realName: nil, isAway: nil, networkID: networkID)
        appendIdentityNotice("\(nick) is now \(user)@\(host).", affectedChannels: affectedChannels, networkID: networkID)
    }

    private func routeAway(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        guard let nick = raw.prefix?.nick else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        let isAway = raw.trailing != nil || !raw.parameters.isEmpty
        updateMemberIdentity(nick: nick, user: nil, host: nil, account: .unchanged, realName: nil, isAway: isAway, networkID: networkID)
    }

    private func routeAccount(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        guard let nick = raw.prefix?.nick else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        let account = normalizedAccount(raw.parameters.first ?? raw.trailing)
        let affectedChannels = updateMemberIdentity(nick: nick, user: nil, host: nil, account: .set(account), realName: nil, isAway: nil, networkID: networkID)
        appendIdentityNotice(account.map { "\(nick) is logged in as \($0)." } ?? "\(nick) logged out.", affectedChannels: affectedChannels, networkID: networkID)
    }

    private func routeSetName(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        guard let nick = raw.prefix?.nick else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        let realName = raw.trailing ?? raw.parameters.first ?? ""
        guard !realName.isEmpty else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        let affectedChannels = updateMemberIdentity(nick: nick, user: nil, host: nil, account: .unchanged, realName: realName, isAway: nil, networkID: networkID)
        appendIdentityNotice("\(nick) is now \(realName).", affectedChannels: affectedChannels, networkID: networkID)
    }

    private func routeBatch(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        guard let marker = raw.parameters.first else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        if marker.hasPrefix("+") {
            let id = String(marker.dropFirst())
            let reference = IRCBatchReference(
                id: id,
                type: raw.parameters.dropFirst().first,
                parameters: Array(raw.parameters.dropFirst(2))
            )
            activeBatches[networkID, default: [:]][id] = reference
            appendServerMessage("Batch \(id) started\(reference.type.map { " (\($0))" } ?? "").", networkID: networkID)
        } else if marker.hasPrefix("-") {
            let id = String(marker.dropFirst())
            activeBatches[networkID]?.removeValue(forKey: id)
            appendServerMessage("Batch \(id) ended.", networkID: networkID)
        } else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
        }
    }

    private func routeWhoisUser(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        guard raw.parameters.count >= 5 else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        let nick = raw.parameters[1]
        let user = raw.parameters[2]
        let host = raw.parameters[3]
        let realName = raw.trailing
        updateMemberIdentity(nick: nick, user: user, host: host, account: .unchanged, realName: realName, isAway: nil, networkID: networkID)
        appendWhoisLine(nick: nick, body: "\(user)@\(host)\(realName.map { " - \($0)" } ?? "")", networkID: networkID)
    }

    private func routeWhoisAway(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        guard raw.parameters.count >= 2 else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        let nick = raw.parameters[1]
        updateMemberIdentity(nick: nick, user: nil, host: nil, account: .unchanged, realName: nil, isAway: true, networkID: networkID)
        appendWhoisLine(nick: nick, body: "away: \(raw.trailing ?? "")", networkID: networkID)
    }

    private func routeWhoisStatus(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        guard raw.parameters.count >= 2 else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        appendWhoisLine(nick: raw.parameters[1], body: raw.trailing ?? raw.parameters.dropFirst(2).joined(separator: " "), networkID: networkID)
    }

    private func routeWhoisServer(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        guard raw.parameters.count >= 3 else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        let nick = raw.parameters[1]
        let server = raw.parameters[2]
        appendWhoisLine(nick: nick, body: "server \(server)\(raw.trailing.map { " - \($0)" } ?? "")", networkID: networkID)
    }

    private func routeWhoisOperator(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        guard raw.parameters.count >= 2 else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        appendWhoisLine(nick: raw.parameters[1], body: raw.trailing ?? "is an IRC operator", networkID: networkID)
    }

    private func routeWhoisIdle(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        guard raw.parameters.count >= 3 else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        let nick = raw.parameters[1]
        let idleSeconds = Int(raw.parameters[2]) ?? 0
        var body = "idle \(formattedDuration(seconds: idleSeconds))"
        if raw.parameters.count >= 4, let signon = TimeInterval(raw.parameters[3]) {
            body += ", signed on \(Date(timeIntervalSince1970: signon).formatted(date: .abbreviated, time: .shortened))"
        }
        appendWhoisLine(nick: nick, body: body, networkID: networkID)
    }

    private func routeWhoisEnd(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        guard raw.parameters.count >= 2 else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        appendWhoisLine(nick: raw.parameters[1], body: raw.trailing ?? "End of WHOIS", networkID: networkID)
    }

    private func routeWhoisChannels(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        guard raw.parameters.count >= 2 else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        let channels = raw.trailing ?? raw.parameters.dropFirst(2).joined(separator: " ")
        appendWhoisLine(nick: raw.parameters[1], body: "channels \(channels)", networkID: networkID)
    }

    private func routeWhoisAccount(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        guard raw.parameters.count >= 3 else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        let nick = raw.parameters[1]
        let account = normalizedAccount(raw.parameters[2])
        updateMemberIdentity(nick: nick, user: nil, host: nil, account: .set(account), realName: nil, isAway: nil, networkID: networkID)
        appendWhoisLine(nick: nick, body: account.map { "logged in as \($0)" } ?? "not logged in", networkID: networkID)
    }

    private func routeWhoisHost(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        guard raw.parameters.count >= 2 else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        appendWhoisLine(nick: raw.parameters[1], body: raw.trailing ?? raw.parameters.dropFirst(2).joined(separator: " "), networkID: networkID)
    }

    private func routeWhoisSecure(_ raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        guard raw.parameters.count >= 2 else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        appendWhoisLine(nick: raw.parameters[1], body: raw.trailing ?? "is using a secure connection", networkID: networkID)
    }

    private func appendWhoisLine(nick: String, body: String, networkID: IRCNetwork.ID) {
        appendServerMessage("[WHOIS \(nick)] \(body)", networkID: networkID)
        ensureBuffer(named: nick, kind: .query, networkID: networkID)
        appendMessage(
            IRCMessage(kind: .serverNotice, sender: "whois", body: body, timestamp: Date()),
            networkID: networkID,
            bufferName: nick
        )
    }

    private func appendIdentityNotice(_ body: String, affectedChannels: [String], networkID: IRCNetwork.ID) {
        guard !affectedChannels.isEmpty else {
            appendServerMessage(body, networkID: networkID)
            return
        }

        for channelName in affectedChannels {
            appendMessage(
                IRCMessage(kind: .serverNotice, sender: "identity", body: body, timestamp: Date()),
                networkID: networkID,
                bufferName: channelName
            )
        }
    }

    private func append(_ message: IRCMessage) {
        appendMessage(message, networkID: selection.networkID, bufferID: selection.bufferID)
    }

    private func appendMessage(_ message: IRCMessage, networkID: IRCNetwork.ID, bufferName: String) {
        guard let bufferID = ensureBuffer(named: bufferName, kind: bufferKind(forBufferName: bufferName), networkID: networkID) else {
            return
        }

        appendMessage(message, networkID: networkID, bufferID: bufferID)
    }

    private func appendMessage(_ message: IRCMessage, networkID: IRCNetwork.ID, bufferID: IRCBuffer.ID?) {
        let event = IRCEvent.message(message)
        let decision = eventPipeline.evaluate(
            event,
            scripts: scripts,
            networkID: networkID,
            bufferID: bufferID
        )
        let runtimeDecision = evaluateScriptRuntime(
            event: event,
            networkID: networkID,
            bufferID: bufferID,
            message: message
        )
        for line in decision.consoleLines {
            appendScriptConsoleLine(line, networkID: networkID)
        }
        for line in runtimeDecision.consoleLines {
            appendScriptConsoleLine(line, networkID: networkID)
        }
        for hook in decision.hooks {
            executeHook(named: hook, event: event, networkID: networkID, bufferID: bufferID)
        }
        sendScriptRuntimeCommands(runtimeDecision.outboundCommands, networkID: networkID)
        guard decision.shouldDisplay, runtimeDecision.shouldDisplay else {
            return
        }

        guard
            let networkIndex = networks.firstIndex(where: { $0.id == networkID }),
            let bufferID,
            let channelIndex = networks[networkIndex].buffers.firstIndex(where: { $0.id == bufferID })
        else {
            return
        }

        var message = message
        message.isHighlighted = message.isHighlighted || decision.isHighlighted
        message.isHighlighted = message.isHighlighted || !runtimeDecision.highlights.isEmpty
        let bufferKind = networks[networkIndex].buffers[channelIndex].kind
        let ownNickname = networks[networkIndex].serverConfiguration?.nickname
        message.isHighlighted = message.isHighlighted || notificationSettings.shouldHighlight(
            message: message,
            ownNickname: ownNickname,
            bufferKind: bufferKind,
            networkID: networkID,
            bufferID: bufferID
        )
        if reconcileEchoMessage(message, networkIndex: networkIndex, bufferIndex: channelIndex) {
            return
        }
        networks[networkIndex].buffers[channelIndex].messages.append(message)

        let selected = selection.networkID == networkID && selection.bufferID == bufferID
        if !selected, notificationSettings.shouldCountUnread(networkID: networkID, bufferID: bufferID) {
            networks[networkIndex].buffers[channelIndex].unreadCount += 1
            networks[networkIndex].unreadCount += 1
        }
        maybeDeliverPlatformNotification(
            message: message,
            network: networks[networkIndex],
            buffer: networks[networkIndex].buffers[channelIndex],
            wasSelected: selected
        )
    }

    private func maybeDeliverPlatformNotification(
        message: IRCMessage,
        network: IRCNetwork,
        buffer: IRCBuffer,
        wasSelected: Bool
    ) {
        guard notificationSettings.isEnabled,
              !wasSelected,
              notificationSettings.shouldCountUnread(networkID: network.id, bufferID: buffer.id),
              message.isHighlighted,
              message.kind == .privmsg || message.kind == .action
        else {
            return
        }

        platformNotifications.deliver(
            title: "\(message.sender) in \(buffer.name)",
            subtitle: network.name,
            body: message.body,
            threadIdentifier: "\(network.id.uuidString):\(buffer.id.uuidString)"
        )
    }

    private func evaluateScriptRuntime(
        event: IRCEvent,
        networkID: IRCNetwork.ID,
        bufferID: IRCBuffer.ID?,
        message: IRCMessage
    ) -> ScriptRuntimeDecision {
        guard let network = networks.first(where: { $0.id == networkID }) else {
            return ScriptRuntimeDecision()
        }
        let buffer = bufferID.flatMap { id in
            network.buffers.first { $0.id == id }
        }
        let scopedScripts = scripts.filter {
            $0.scope.matches(networkID: networkID, bufferID: bufferID)
        }
        let context = ScriptEventContext(
            eventKind: event.kind,
            networkName: network.name,
            bufferName: buffer?.name,
            sender: message.sender,
            body: message.body,
            timestamp: message.timestamp
        )
        return scriptRuntime.evaluateSync(context, scripts: scopedScripts)
    }

    private func sendScriptRuntimeCommands(_ commands: [String], networkID: IRCNetwork.ID) {
        guard !commands.isEmpty else {
            return
        }

        guard let session = sessions[networkID] else {
            appendScriptConsoleLine("Script produced \(commands.count) command(s), but the network is disconnected.", networkID: networkID)
            return
        }

        Task { [session, commands] in
            for command in commands {
                try? await session.sendRaw(command)
            }
        }
    }

    private func appendServerMessage(_ body: String, networkID: IRCNetwork.ID, kind: IRCMessageKind = .serverNotice) {
        let bufferID = ensureStatusChannel(networkID: networkID)
        appendMessage(IRCMessage(kind: kind, sender: "server", body: body, timestamp: Date()), networkID: networkID, bufferID: bufferID)
    }

    private func appendScriptConsoleLine(_ body: String, networkID: IRCNetwork.ID) {
        guard
            let networkIndex = networks.firstIndex(where: { $0.id == networkID }),
            let bufferID = ensureStatusChannel(networkID: networkID),
            let bufferIndex = networks[networkIndex].buffers.firstIndex(where: { $0.id == bufferID })
        else {
            return
        }

        networks[networkIndex].buffers[bufferIndex].messages.append(
            IRCMessage(kind: .serverNotice, sender: "scripts", body: body, timestamp: Date(), isHighlighted: true)
        )
    }

    private func reconcileEchoMessage(_ message: IRCMessage, networkIndex: Int, bufferIndex: Int) -> Bool {
        guard let clientMessageID = message.clientMessageID else {
            return false
        }

        guard let messageIndex = networks[networkIndex].buffers[bufferIndex].messages.firstIndex(where: { $0.clientMessageID == clientMessageID }) else {
            return false
        }

        var existing = networks[networkIndex].buffers[bufferIndex].messages[messageIndex]
        existing.timestamp = message.timestamp
        existing.account = message.account ?? existing.account
        existing.tags = message.tags
        existing.batch = message.batch ?? existing.batch
        existing.label = message.label ?? existing.label
        existing.isHighlighted = existing.isHighlighted || message.isHighlighted
        networks[networkIndex].buffers[bufferIndex].messages[messageIndex] = existing
        return true
    }

    private func executeHook(named name: String, event: IRCEvent, networkID: IRCNetwork.ID, bufferID: IRCBuffer.ID?) {
        guard let hook = hooks.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
            appendScriptConsoleLine("Hook \(name) matched but no hook command is defined.", networkID: networkID)
            return
        }

        guard hook.isEnabled else {
            appendScriptConsoleLine("Hook \(hook.name) matched but is disabled.", networkID: networkID)
            return
        }

        let command = expandHookTemplate(hook.commandTemplate, event: event, networkID: networkID, bufferID: bufferID)
        guard !command.isEmpty else {
            appendScriptConsoleLine("Hook \(hook.name) produced an empty command.", networkID: networkID)
            return
        }

        appendScriptConsoleLine("Hook \(hook.name) -> \(command)", networkID: networkID)
        guard let session = sessions[networkID] else {
            appendScriptConsoleLine("Hook \(hook.name) could not run because the network is disconnected.", networkID: networkID)
            return
        }

        Task { [session] in
            try? await session.sendRaw(command)
        }
    }

    private func expandHookTemplate(_ template: String, event: IRCEvent, networkID: IRCNetwork.ID, bufferID: IRCBuffer.ID?) -> String {
        let network = networks.first { $0.id == networkID }
        let buffer = network?.buffers.first { $0.id == bufferID }
        let message: IRCMessage?
        if case .message(let eventMessage) = event {
            message = eventMessage
        } else {
            message = nil
        }
        let member = message.flatMap { eventMessage in
            buffer?.members.first { $0.nick.caseInsensitiveCompare(eventMessage.sender) == .orderedSame }
        }

        let replacements: [String: String] = [
            "network": network?.name ?? "",
            "buffer": buffer?.name ?? "",
            "kind": event.kind.rawValue,
            "sender": message?.sender ?? "",
            "text": event.text,
            "account": message?.account ?? member?.account ?? "",
            "host": member?.host ?? "",
            "realname": member?.realName ?? "",
            "batch": message?.batch?.id ?? "",
            "label": message?.label ?? "",
            "timestamp": hookTimestampFormatter.string(from: message?.timestamp ?? Date())
        ]

        var expanded = template
        for (key, value) in replacements {
            expanded = expanded.replacingOccurrences(of: "{\(key)}", with: value)
        }
        return expanded.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hookTimestampFormatter: ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }

    @discardableResult
    private func ensureStatusChannel(networkID: IRCNetwork.ID) -> IRCBuffer.ID? {
        ensureBuffer(named: "Status", kind: .status, networkID: networkID)
    }

    @discardableResult
    private func ensureChannel(named name: String, networkID: IRCNetwork.ID) -> IRCBuffer.ID? {
        ensureBuffer(named: name, kind: .channel, networkID: networkID)
    }

    @discardableResult
    private func ensureBuffer(named name: String, kind: IRCBufferKind, networkID: IRCNetwork.ID) -> IRCBuffer.ID? {
        guard let networkIndex = networks.firstIndex(where: { $0.id == networkID }) else {
            return nil
        }

        if let buffer = networks[networkIndex].buffers.first(where: { $0.name == name }) {
            return buffer.id
        }

        let buffer = IRCBuffer(kind: kind, name: name, topic: kind == .status ? "Connection and server messages." : "", messages: [], members: [])
        networks[networkIndex].buffers.append(buffer)
        if networks[networkIndex].buffers.count == 1 {
            selection = BufferSelection(networkID: networkID, bufferID: buffer.id)
        }
        return buffer.id
    }

    private func updateConnectionState(networkID: IRCNetwork.ID, state: ConnectionState) {
        guard let index = networks.firstIndex(where: { $0.id == networkID }) else {
            return
        }

        networks[index].connectionState = state
    }

    private func updateCapabilityProfile(networkID: IRCNetwork.ID, profile: IRCCapabilityProfile) {
        guard let index = networks.firstIndex(where: { $0.id == networkID }) else {
            return
        }

        networks[index].capabilityProfile = profile
    }

    private func clearUnread(networkID: IRCNetwork.ID, bufferID: IRCBuffer.ID?) {
        guard
            let networkIndex = networks.firstIndex(where: { $0.id == networkID }),
            let bufferID,
            let channelIndex = networks[networkIndex].buffers.firstIndex(where: { $0.id == bufferID })
        else {
            return
        }

        let cleared = networks[networkIndex].buffers[channelIndex].unreadCount
        networks[networkIndex].buffers[channelIndex].unreadCount = 0
        networks[networkIndex].unreadCount = max(0, networks[networkIndex].unreadCount - cleared)
    }

    private var selectedIRCBufferName: String? {
        guard let buffer = selectedBuffer, buffer.kind == .channel else {
            return nil
        }

        return buffer.name
    }

    private func selectChannel(named name: String, networkID: IRCNetwork.ID) {
        guard
            let network = networks.first(where: { $0.id == networkID }),
            let buffer = network.buffers.first(where: { $0.name == name })
        else {
            return
        }

        select(buffer: buffer, in: network)
    }

    private func parseCommandBody(_ body: String) -> (command: String?, arguments: String) {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return (nil, "")
        }

        let parts = trimmed.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        let command = parts.first.map(String.init)
        let arguments = parts.count == 2 ? String(parts[1]) : ""
        return (command, arguments)
    }

    private func isChannelName(_ value: String) -> Bool {
        value.hasPrefix("#") || value.hasPrefix("&") || value.hasPrefix("+") || value.hasPrefix("!")
    }

    private func isChannelName(_ value: String, networkID: IRCNetwork.ID) -> Bool {
        guard let first = value.first,
              let network = networks.first(where: { $0.id == networkID }) else {
            return isChannelName(value)
        }
        return network.serverFeatures.channelTypes.contains(first)
    }

    private func clearTransientChannelState(networkID: IRCNetwork.ID) {
        guard let networkIndex = networks.firstIndex(where: { $0.id == networkID }) else {
            return
        }
        for bufferIndex in networks[networkIndex].buffers.indices
        where networks[networkIndex].buffers[bufferIndex].kind == .channel {
            networks[networkIndex].buffers[bufferIndex].isJoined = false
            networks[networkIndex].buffers[bufferIndex].members = []
        }
    }

    private func normalizedChannelName(_ value: String) -> String {
        isChannelName(value) ? value : "#\(value)"
    }

    private var selectedChannelName: String? {
        selectedChannelName(networkID: selection.networkID)
    }

    private func selectedChannelName(networkID: IRCNetwork.ID) -> String? {
        guard
            selection.networkID == networkID,
            let buffer = selectedBuffer,
            buffer.kind == .channel
        else {
            return nil
        }

        return buffer.name
    }

    private func banMask(for nick: String) -> String {
        guard let member = selectedMembers.first(where: {
            $0.nick.caseInsensitiveCompare(nick) == .orderedSame
        }) else {
            return "\(nick)!*@*"
        }

        if let host = member.host, !host.isEmpty {
            return "*!*@\(host)"
        }
        return "\(member.nick)!*@*"
    }

    private func topicDisplay(_ topic: String) -> String {
        topic.isEmpty ? "No topic" : topic
    }

    private func formattedDuration(seconds: Int) -> String {
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let remainingSeconds = seconds % 60

        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }
        if minutes > 0 {
            return "\(minutes)m \(remainingSeconds)s"
        }
        return "\(remainingSeconds)s"
    }

    private func bufferKind(forBufferName name: String) -> IRCBufferKind {
        if name == "Status" {
            return .status
        }
        return isChannelName(name) ? .channel : .query
    }

    private func messageKind(forPrivmsgBody body: String?) -> IRCMessageKind {
        guard let body else {
            return .privmsg
        }

        return body.hasPrefix("\u{1}ACTION ") && body.hasSuffix("\u{1}") ? .action : .privmsg
    }

    private func displayBody(_ body: String, kind: IRCMessageKind) -> String {
        guard kind == .action else {
            return body
        }

        var value = body
        if value.hasPrefix("\u{1}ACTION ") {
            value.removeFirst(8)
        }
        if value.hasSuffix("\u{1}") {
            value.removeLast()
        }
        return value
    }

    private func serverLine(from raw: RawIRCMessage) -> String {
        let source = raw.prefix?.rawValue ?? "server"
        let params = raw.parameters.joined(separator: " ")
        let trailing = raw.trailing.map { ":\($0)" } ?? ""
        return ["[\(raw.command.rawValue)]", source, params, trailing]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private func standardReplyLine(from raw: RawIRCMessage) -> String {
        let command = raw.parameters.first ?? "*"
        let code = raw.parameters.dropFirst().first ?? "UNKNOWN"
        let context = raw.parameters.dropFirst(2).joined(separator: " ")
        let description = raw.trailing ?? ""
        return [raw.command.rawValue, command, code, context, description]
            .filter { !$0.isEmpty }
            .joined(separator: " — ")
    }

    private func capabilityLine(from raw: RawIRCMessage) -> String {
        let subcommand = raw.parameters.dropFirst().first ?? "CAP"
        let details = raw.trailing ?? raw.parameters.dropFirst(2).joined(separator: " ")
        return "CAP \(subcommand): \(details)"
    }

    private func timestamp(from raw: RawIRCMessage) -> Date? {
        guard let value = raw.tags["time"] ?? nil else {
            return nil
        }

        let fractionalFormatter = ISO8601DateFormatter()
        fractionalFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractionalFormatter.date(from: value) {
            return date
        }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }

    private func batchReference(from raw: RawIRCMessage, networkID: IRCNetwork.ID) -> IRCBatchReference? {
        guard let batchID = raw.tags["batch"] ?? nil else {
            return nil
        }

        if let reference = activeBatches[networkID]?[batchID] {
            return reference
        }

        return IRCBatchReference(id: batchID)
    }

    private func updateTopic(from raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        guard raw.parameters.count >= 2 else {
            return
        }

        let channelName = raw.parameters[1]
        updateTopic(channelName: channelName, topic: raw.trailing ?? "", networkID: networkID)
    }

    private func clearTopic(from raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        guard raw.parameters.count >= 2 else {
            return
        }

        updateTopic(channelName: raw.parameters[1], topic: "", networkID: networkID)
    }

    private func appendTopicMetadata(from raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        guard raw.parameters.count >= 4 else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        let channelName = raw.parameters[1]
        let setter = raw.parameters[2]
        let timestamp = TimeInterval(raw.parameters[3]).map { Date(timeIntervalSince1970: $0) }
        let body = timestamp.map {
            "Topic set by \(setter) at \($0.formatted(date: .abbreviated, time: .shortened))"
        } ?? "Topic set by \(setter)"
        appendMessage(
            IRCMessage(kind: .serverNotice, sender: "topic", body: body, timestamp: Date()),
            networkID: networkID,
            bufferName: channelName
        )
    }

    private func updateTopic(channelName: String, topic: String, networkID: IRCNetwork.ID) {
        guard
            let networkIndex = networks.firstIndex(where: { $0.id == networkID }),
            let bufferID = ensureBuffer(named: channelName, kind: .channel, networkID: networkID),
            let bufferIndex = networks[networkIndex].buffers.firstIndex(where: { $0.id == bufferID })
        else {
            return
        }

        networks[networkIndex].buffers[bufferIndex].topic = topic
    }

    private func updateISupport(from raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        guard let networkIndex = networks.firstIndex(where: { $0.id == networkID }) else {
            return
        }
        networks[networkIndex].serverFeatures.applyISupport(parameters: raw.parameters.dropFirst())
    }

    private func updateJoinedState(channelName: String, isJoined: Bool, networkID: IRCNetwork.ID) {
        guard
            let networkIndex = networks.firstIndex(where: { $0.id == networkID }),
            let bufferIndex = networks[networkIndex].buffers.firstIndex(where: {
                networks[networkIndex].serverFeatures.caseMapping.fold($0.name)
                    == networks[networkIndex].serverFeatures.caseMapping.fold(channelName)
            })
        else {
            return
        }

        networks[networkIndex].buffers[bufferIndex].isJoined = isJoined
        if !isJoined {
            networks[networkIndex].buffers[bufferIndex].members.removeAll()
        }
    }

    private func isOwnNickname(_ nick: String, networkID: IRCNetwork.ID) -> Bool {
        guard let network = networks.first(where: { $0.id == networkID }),
              let ownNickname = network.serverConfiguration?.nickname else {
            return false
        }
        return network.serverFeatures.caseMapping.fold(nick)
            == network.serverFeatures.caseMapping.fold(ownNickname)
    }

    private func updateOwnNickname(_ nick: String, networkID: IRCNetwork.ID) {
        guard let networkIndex = networks.firstIndex(where: { $0.id == networkID }),
              networks[networkIndex].serverConfiguration != nil else {
            return
        }

        networks[networkIndex].serverConfiguration?.nickname = nick
    }

    private func updateNames(from raw: RawIRCMessage, networkID: IRCNetwork.ID) {
        guard raw.parameters.count >= 3, let names = raw.trailing else {
            appendServerMessage(serverLine(from: raw), networkID: networkID)
            return
        }

        let channelName = raw.parameters[2]
        guard
            let networkIndex = networks.firstIndex(where: { $0.id == networkID }),
            let bufferID = ensureBuffer(named: channelName, kind: .channel, networkID: networkID),
            let bufferIndex = networks[networkIndex].buffers.firstIndex(where: { $0.id == bufferID })
        else {
            return
        }

        let features = networks[networkIndex].serverFeatures
        let parsedMembers = IRCNamesParser(prefixModes: features.prefixModeMap()).parse(names)
        var mergedMembers = Dictionary(uniqueKeysWithValues: networks[networkIndex].buffers[bufferIndex].members.map { (features.caseMapping.fold($0.nick), $0) })
        for member in parsedMembers {
            mergedMembers[features.caseMapping.fold(member.nick)] = member
        }

        networks[networkIndex].buffers[bufferIndex].members = sortedMembers(Array(mergedMembers.values))
    }

    private func upsertMember(_ member: ChannelMember, channelName: String, networkID: IRCNetwork.ID) {
        guard
            let networkIndex = networks.firstIndex(where: { $0.id == networkID }),
            let bufferID = ensureBuffer(named: channelName, kind: .channel, networkID: networkID),
            let bufferIndex = networks[networkIndex].buffers.firstIndex(where: { $0.id == bufferID })
        else {
            return
        }

        if let memberIndex = networks[networkIndex].buffers[bufferIndex].members.firstIndex(where: { $0.nick.caseInsensitiveCompare(member.nick) == .orderedSame }) {
            let existing = networks[networkIndex].buffers[bufferIndex].members[memberIndex]
            networks[networkIndex].buffers[bufferIndex].members[memberIndex] = mergeMember(existing: existing, update: member)
        } else {
            networks[networkIndex].buffers[bufferIndex].members.append(member)
        }

        networks[networkIndex].buffers[bufferIndex].members = sortedMembers(networks[networkIndex].buffers[bufferIndex].members)
    }

    private func removeMember(nick: String, channelName: String, networkID: IRCNetwork.ID) {
        guard
            let networkIndex = networks.firstIndex(where: { $0.id == networkID }),
            let bufferIndex = networks[networkIndex].buffers.firstIndex(where: { $0.name == channelName })
        else {
            return
        }

        networks[networkIndex].buffers[bufferIndex].members.removeAll { $0.nick.caseInsensitiveCompare(nick) == .orderedSame }
    }

    @discardableResult
    private func removeMemberFromAllChannels(nick: String, networkID: IRCNetwork.ID) -> [String] {
        guard let networkIndex = networks.firstIndex(where: { $0.id == networkID }) else {
            return []
        }

        var affectedChannels: [String] = []
        for bufferIndex in networks[networkIndex].buffers.indices where networks[networkIndex].buffers[bufferIndex].kind == .channel {
            let originalCount = networks[networkIndex].buffers[bufferIndex].members.count
            networks[networkIndex].buffers[bufferIndex].members.removeAll { $0.nick.caseInsensitiveCompare(nick) == .orderedSame }
            if networks[networkIndex].buffers[bufferIndex].members.count != originalCount {
                affectedChannels.append(networks[networkIndex].buffers[bufferIndex].name)
            }
        }
        return affectedChannels
    }

    @discardableResult
    private func renameMember(oldNick: String, newNick: String, networkID: IRCNetwork.ID) -> [String] {
        guard let networkIndex = networks.firstIndex(where: { $0.id == networkID }) else {
            return []
        }

        var affectedChannels: [String] = []
        for bufferIndex in networks[networkIndex].buffers.indices where networks[networkIndex].buffers[bufferIndex].kind == .channel {
            guard let memberIndex = networks[networkIndex].buffers[bufferIndex].members.firstIndex(where: { $0.nick.caseInsensitiveCompare(oldNick) == .orderedSame }) else {
                continue
            }

            networks[networkIndex].buffers[bufferIndex].members[memberIndex].nick = newNick
            networks[networkIndex].buffers[bufferIndex].members = sortedMembers(networks[networkIndex].buffers[bufferIndex].members)
            affectedChannels.append(networks[networkIndex].buffers[bufferIndex].name)
        }
        return affectedChannels
    }

    @discardableResult
    private func updateMemberIdentity(
        nick: String,
        user: String?,
        host: String?,
        account: MemberAccountUpdate,
        realName: String?,
        isAway: Bool?,
        networkID: IRCNetwork.ID
    ) -> [String] {
        guard let networkIndex = networks.firstIndex(where: { $0.id == networkID }) else {
            return []
        }

        var affectedChannels: [String] = []
        for bufferIndex in networks[networkIndex].buffers.indices where networks[networkIndex].buffers[bufferIndex].kind == .channel {
            guard let memberIndex = networks[networkIndex].buffers[bufferIndex].members.firstIndex(where: { $0.nick.caseInsensitiveCompare(nick) == .orderedSame }) else {
                continue
            }

            affectedChannels.append(networks[networkIndex].buffers[bufferIndex].name)
            if let user {
                networks[networkIndex].buffers[bufferIndex].members[memberIndex].user = user
            }
            if let host {
                networks[networkIndex].buffers[bufferIndex].members[memberIndex].host = host
            }
            switch account {
            case .unchanged:
                break
            case .set(let value):
                networks[networkIndex].buffers[bufferIndex].members[memberIndex].account = value
            }
            if let realName {
                networks[networkIndex].buffers[bufferIndex].members[memberIndex].realName = realName
            }
            if let isAway {
                networks[networkIndex].buffers[bufferIndex].members[memberIndex].isAway = isAway
            }
        }
        return affectedChannels
    }

    private func applyMemberModes(_ modeParameters: ArraySlice<String>, channelName: String, networkID: IRCNetwork.ID) {
        guard let modes = modeParameters.first else {
            return
        }

        var adding = true
        let features = networks.first(where: { $0.id == networkID })?.serverFeatures ?? IRCServerFeatures()
        var nickArguments = Array(modeParameters.dropFirst())
        for modeCharacter in modes {
            switch modeCharacter {
            case "+":
                adding = true
            case "-":
                adding = false
            default:
                guard let mode = features.memberMode(forMode: modeCharacter), !nickArguments.isEmpty else {
                    continue
                }

                let nick = nickArguments.removeFirst()
                if adding {
                    upsertMember(ChannelMember(nick: nick, mode: mode), channelName: channelName, networkID: networkID)
                } else {
                    removeMemberMode(nick: nick, mode: mode, channelName: channelName, networkID: networkID)
                }
            }
        }
    }

    private func removeMemberMode(nick: String, mode: MemberMode, channelName: String, networkID: IRCNetwork.ID) {
        guard
            let networkIndex = networks.firstIndex(where: { $0.id == networkID }),
            let bufferIndex = networks[networkIndex].buffers.firstIndex(where: { $0.name == channelName }),
            let memberIndex = networks[networkIndex].buffers[bufferIndex].members.firstIndex(where: { $0.nick.caseInsensitiveCompare(nick) == .orderedSame })
        else {
            return
        }

        networks[networkIndex].buffers[bufferIndex].members[memberIndex].modes.remove(mode)
        networks[networkIndex].buffers[bufferIndex].members = sortedMembers(networks[networkIndex].buffers[bufferIndex].members)
    }

    private func mergeMember(existing: ChannelMember, update: ChannelMember) -> ChannelMember {
        ChannelMember(
            id: existing.id,
            nick: update.nick,
            modes: existing.modes.union(update.modes),
            user: update.user ?? existing.user,
            host: update.host ?? existing.host,
            account: update.account ?? existing.account,
            realName: update.realName ?? existing.realName,
            isAway: existing.isAway || update.isAway
        )
    }

    private func sortedMembers(_ members: [ChannelMember]) -> [ChannelMember] {
        members.sorted { lhs, rhs in
            if lhs.mode.rank == rhs.mode.rank {
                return lhs.nick.localizedCaseInsensitiveCompare(rhs.nick) == .orderedAscending
            }
            return lhs.mode.rank > rhs.mode.rank
        }
    }

    private func normalizedAccount(_ value: String?) -> String? {
        guard let value, !value.isEmpty, value != "*" else {
            return nil
        }
        return value
    }

    private var clientMessageIDTag: String {
        "draft/client-message-id"
    }

    private func makeClientMessageID() -> String {
        "flume-\(UUID().uuidString.lowercased())"
    }

    private func redactedOutboundLine(_ line: String) -> String {
        line.uppercased().hasPrefix("PASS ") ? "PASS <redacted>" : line
    }

    private static func statusChannel() -> IRCBuffer {
        IRCBuffer(kind: .status, name: "Status", topic: "Connection and server messages.", messages: [], members: [])
    }
}

struct ChannelModeChange: Equatable, Sendable {
    var mode: String
    var isEnabled: Bool
    var argument: String?
}

struct ChannelListState: Equatable, Sendable {
    var isLoading: Bool = false
    var channels: [ChannelListEntry] = []

    mutating func upsert(_ entry: ChannelListEntry) {
        if let index = channels.firstIndex(where: { $0.name.caseInsensitiveCompare(entry.name) == .orderedSame }) {
            channels[index] = entry
        } else {
            channels.append(entry)
        }
        channels.sort {
            if $0.visibleUsers == $1.visibleUsers {
                return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            return $0.visibleUsers > $1.visibleUsers
        }
    }
}

struct ChannelListEntry: Identifiable, Equatable, Sendable {
    var name: String
    var visibleUsers: Int
    var topic: String

    var id: String { name.lowercased() }
}

private extension IRCMessage {
    var clientMessageID: String? {
        clientOnlyTags["draft/client-message-id"]
            ?? tags["+draft/client-message-id"] ?? nil
            ?? tags["draft/client-message-id"] ?? nil
    }
}

private enum MemberAccountUpdate {
    case unchanged
    case set(String?)
}

private extension MemberMode {
    var modeCharacter: Character? {
        switch self {
        case .owner:
            "q"
        case .admin:
            "a"
        case .operatorUser:
            "o"
        case .halfOperator:
            "h"
        case .voiced:
            "v"
        case .normal:
            nil
        }
    }

    var commandName: String {
        switch self {
        case .operatorUser:
            "op"
        case .voiced:
            "voice"
        case .halfOperator:
            "halfop"
        case .admin:
            "admin"
        case .owner:
            "owner"
        case .normal:
            "mode"
        }
    }
}

enum SheetDestination: Identifiable, Hashable {
    case serverSettings(networkID: IRCNetwork.ID?)
    case commandPalette
    case scriptEditor
    case themeEditor
    case notificationSettings
    case channelList(networkID: IRCNetwork.ID)
    case topicEditor(networkID: IRCNetwork.ID, bufferID: IRCBuffer.ID)

    var id: String {
        switch self {
        case .serverSettings(let networkID):
            networkID.map { "server-settings-\($0.uuidString)" } ?? "server-settings-new"
        case .commandPalette:
            "command-palette"
        case .scriptEditor:
            "script-editor"
        case .themeEditor:
            "theme-editor"
        case .notificationSettings:
            "notification-settings"
        case .channelList(let networkID):
            "channel-list-\(networkID.uuidString)"
        case .topicEditor(let networkID, let bufferID):
            "topic-editor-\(networkID.uuidString)-\(bufferID.uuidString)"
        }
    }
}

struct BufferSelection: Codable, Equatable, Sendable {
    var networkID: IRCNetwork.ID
    var bufferID: IRCBuffer.ID?
}

struct CommandPaletteItem: Identifiable {
    let id = UUID()
    var title: String
    var subtitle: String
    var systemImage: String
    var action: @MainActor () -> Void
}

struct ServerSettingsDraft: Equatable {
    var networkID: IRCNetwork.ID?
    var name: String
    var host: String
    var port: UInt16
    var useTLS: Bool
    var certificatePolicy: IRCCertificatePolicy
    var nickname: String
    var username: String
    var realName: String
    var identityProfiles: [IRCIdentityProfile]
    var selectedIdentityProfileID: IRCIdentityProfile.ID?
    var password: String
    var saslUsername: String
    var saslPassword: String
    var requestedCapabilities: [String]
    var autoJoinChannels: [String]
    var autoConnect: Bool

    init(network: IRCNetwork?, credentials: NetworkCredentials = NetworkCredentials()) {
        networkID = network?.id
        name = network?.name ?? "New Network"

        if let configuration = network?.serverConfiguration {
            host = configuration.host
            port = configuration.port
            useTLS = configuration.useTLS
            certificatePolicy = configuration.certificatePolicy
            nickname = configuration.nickname
            username = configuration.username
            realName = configuration.realName
            identityProfiles = configuration.identityProfiles
            selectedIdentityProfileID = configuration.selectedIdentityProfileID
            password = credentials.serverPassword ?? configuration.password ?? ""
            saslUsername = configuration.saslUsername ?? ""
            saslPassword = credentials.saslPassword ?? configuration.saslPassword ?? ""
            requestedCapabilities = configuration.requestedCapabilities
            autoJoinChannels = configuration.autoJoinChannels
            autoConnect = configuration.autoConnect
        } else {
            host = "irc.libera.chat"
            port = 6697
            useTLS = true
            certificatePolicy = .systemTrust
            nickname = "emilio"
            username = "emilio"
            realName = "emilio"
            let profile = IRCIdentityProfile(name: "Default", nickname: "emilio")
            identityProfiles = [profile]
            selectedIdentityProfileID = profile.id
            password = ""
            saslUsername = ""
            saslPassword = ""
            requestedCapabilities = IRCCapabilityProfile.modernDefaults
            autoJoinChannels = []
            autoConnect = false
        }
    }

    mutating func selectIdentityProfile(_ id: IRCIdentityProfile.ID?) {
        upsertCurrentIdentityProfile()
        guard let id, let profile = identityProfiles.first(where: { $0.id == id }) else {
            return
        }

        selectedIdentityProfileID = profile.id
        nickname = profile.nickname
        username = profile.username
        realName = profile.realName
        saslUsername = profile.saslUsername ?? ""
    }

    mutating func upsertCurrentIdentityProfile() {
        let profile = IRCIdentityProfile(
            id: selectedIdentityProfileID ?? UUID(),
            name: selectedIdentityProfileName,
            nickname: nickname,
            username: username.isEmpty ? nickname : username,
            realName: realName.isEmpty ? nickname : realName,
            saslUsername: saslUsername.isEmpty ? nil : saslUsername
        ).normalized()

        if let index = identityProfiles.firstIndex(where: { $0.id == profile.id }) {
            identityProfiles[index] = profile
        } else {
            identityProfiles.append(profile)
        }
        selectedIdentityProfileID = profile.id
    }

    mutating func addIdentityProfile() {
        upsertCurrentIdentityProfile()
        let profile = IRCIdentityProfile(
            name: "Identity \(identityProfiles.count + 1)",
            nickname: nickname,
            username: username.isEmpty ? nickname : username,
            realName: realName.isEmpty ? nickname : realName,
            saslUsername: saslUsername.isEmpty ? nil : saslUsername
        ).normalized()
        identityProfiles.append(profile)
        selectIdentityProfile(profile.id)
    }

    mutating func removeSelectedIdentityProfile() {
        guard let selectedIdentityProfileID, identityProfiles.count > 1 else {
            return
        }

        identityProfiles.removeAll { $0.id == selectedIdentityProfileID }
        selectIdentityProfile(identityProfiles.first?.id)
    }

    var selectedIdentityProfileName: String {
        identityProfiles.first { $0.id == selectedIdentityProfileID }?.name ?? "Default"
    }

    mutating func setSelectedIdentityProfileName(_ name: String) {
        guard let selectedIdentityProfileID,
              let index = identityProfiles.firstIndex(where: { $0.id == selectedIdentityProfileID })
        else {
            return
        }

        identityProfiles[index].name = name
    }
}

private extension IRCServerConfiguration {
    func removingStoredCredentials() -> IRCServerConfiguration {
        IRCServerConfiguration(
            host: host,
            port: port,
            useTLS: useTLS,
            certificatePolicy: certificatePolicy,
            nickname: nickname,
            username: username,
            realName: realName,
            identityProfiles: identityProfiles,
            selectedIdentityProfileID: selectedIdentityProfileID,
            password: nil,
            saslUsername: saslUsername,
            saslPassword: nil,
            requestedCapabilities: requestedCapabilities,
            autoJoinChannels: autoJoinChannels,
            autoConnect: autoConnect
        )
    }
}
