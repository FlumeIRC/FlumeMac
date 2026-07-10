import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var openedDetachedBufferIDs = Set<DetachedBuffer.ID>()

    var body: some View {
        IRCWorkspaceView()
            .environment(\.flumeTheme, model.selectedTheme)
            .preferredColorScheme(.dark)
            .background(model.selectedTheme.transcriptTint)
            .sheet(item: $model.presentedSheet) { destination in
                switch destination {
                case .serverSettings(let networkID):
                    ServerSettingsSheet(
                        draft: model.serverSettingsDraft(for: networkID)
                    )
                    .environmentObject(model)
                    .environment(\.flumeTheme, model.selectedTheme)
                case .commandPalette:
                    CommandPaletteView()
                        .environmentObject(model)
                        .environment(\.flumeTheme, model.selectedTheme)
                case .scriptEditor:
                    ScriptEditorSheet(scripts: model.scripts, hooks: model.hooks)
                        .environmentObject(model)
                        .environment(\.flumeTheme, model.selectedTheme)
                case .themeEditor:
                    ThemeEditorSheet(customThemes: model.customThemes, selectedTheme: model.selectedTheme)
                        .environmentObject(model)
                        .environment(\.flumeTheme, model.selectedTheme)
                case .notificationSettings:
                    NotificationSettingsSheet(settings: model.notificationSettings, networks: model.networks)
                        .environmentObject(model)
                        .environment(\.flumeTheme, model.selectedTheme)
                case .channelList(let networkID):
                    ChannelListSheet(networkID: networkID)
                        .environmentObject(model)
                        .environment(\.flumeTheme, model.selectedTheme)
                case .topicEditor(let networkID, let bufferID):
                    if let buffer = model.buffer(networkID: networkID, bufferID: bufferID) {
                        TopicEditorSheet(networkID: networkID, bufferID: bufferID, channelName: buffer.name, initialTopic: buffer.topic)
                            .environmentObject(model)
                            .environment(\.flumeTheme, model.selectedTheme)
                    } else {
                        ContentUnavailableView("Channel Unavailable", systemImage: "number")
                    }
                }
            }
            .onAppear {
                openDetachedBuffers(model.detachedBuffers)
            }
            .onChange(of: model.detachedBuffers) { _, detachedBuffers in
                openDetachedBuffers(detachedBuffers)
            }
    }

    private func openDetachedBuffers(_ detachedBuffers: [DetachedBuffer]) {
        let currentIDs = Set(detachedBuffers.map(\.id))
        openedDetachedBufferIDs.formIntersection(currentIDs)

        for detached in detachedBuffers where !openedDetachedBufferIDs.contains(detached.id) {
            openedDetachedBufferIDs.insert(detached.id)
            openWindow(value: detached)
        }
    }
}
