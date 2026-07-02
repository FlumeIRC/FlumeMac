import SwiftUI

#if os(macOS)
import AppKit
#endif

@main
struct FlumeMacApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #endif
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                #if os(macOS)
                .frame(minWidth: 1040, minHeight: 680)
                #endif
        }
        #if os(macOS)
        .windowStyle(.hiddenTitleBar)
        .commands {
            SidebarCommands()
            CommandMenu("Flume") {
                Button("Command Palette") {
                    model.presentCommandPalette()
                }
                .keyboardShortcut("k", modifiers: .command)

                Button("Filters & Hooks") {
                    model.presentScriptEditor()
                }
                .keyboardShortcut(",", modifiers: [.command, .shift])

                Picker("Theme", selection: $model.selectedThemeID) {
                    ForEach(model.allThemes) { theme in
                        Text(theme.name).tag(theme.id)
                    }
                }

                Button("Theme Editor") {
                    model.presentThemeEditor()
                }
            }
            CommandMenu("Layout") {
                Picker("Presentation", selection: $model.workspaceLayout.presentation) {
                    ForEach(WorkspacePresentation.allCases, id: \.self) { presentation in
                        Text(presentation.title).tag(presentation)
                    }
                }

                Divider()

                Picker("Network Pane", selection: $model.workspaceLayout.networkPaneMode) {
                    ForEach(NetworkPaneMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                Toggle("Show Buffers", isOn: $model.workspaceLayout.showsBuffers)
                Toggle("Show Members", isOn: $model.workspaceLayout.showsMembers)

                Divider()

                Button("Reset Layout") {
                    model.resetWorkspaceLayout()
                }
            }
        }
        #endif

        WindowGroup("Buffer", for: DetachedBuffer.self) { $detached in
            DetachedBufferWindow(detached: detached)
                .environmentObject(model)
                .environment(\.flumeTheme, model.selectedTheme)
                .preferredColorScheme(.dark)
                #if os(macOS)
                .frame(minWidth: 520, minHeight: 420)
                #endif
        }
    }
}

#if os(macOS)
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)

        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            NSApp.windows.first?.makeKeyAndOrderFront(nil)
        }
    }
}
#endif
