import SwiftUI

struct WorkspaceLayoutMenu: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Menu {
            Picker("Presentation", selection: $model.workspaceLayout.presentation) {
                ForEach(WorkspacePresentation.allCases, id: \.self) { presentation in
                    Text(presentation.title).tag(presentation)
                }
            }

            Picker("Network Pane", selection: $model.workspaceLayout.networkPaneMode) {
                ForEach(NetworkPaneMode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }

            Divider()

            Toggle("Show Buffers", isOn: $model.workspaceLayout.showsBuffers)
            Toggle("Show Members", isOn: $model.workspaceLayout.showsMembers)

            Divider()

            Button("Reset Layout") {
                model.resetWorkspaceLayout()
            }
        } label: {
            Image(systemName: "sidebar.left")
                .frame(width: 24, height: 24)
        }
        .menuStyle(.borderlessButton)
        .accessibilityLabel("Workspace Layout")
        .help("Workspace layout")
    }
}
