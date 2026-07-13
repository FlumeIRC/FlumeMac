import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct WorkspaceLayoutMenu: View {
    @EnvironmentObject private var model: AppModel
    @State private var isImportingWorkspace = false
    @State private var isExportingWorkspace = false
    @State private var workspaceErrorMessage: String?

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

            Button(role: .destructive) {
                model.clearScrollback()
            } label: {
                Label("Clear Scrollback", systemImage: "trash")
            }

            Button {
                isImportingWorkspace = true
            } label: {
                Label("Import Workspace", systemImage: "square.and.arrow.down")
            }

            Button {
                isExportingWorkspace = true
            } label: {
                Label("Export Workspace", systemImage: "square.and.arrow.up")
            }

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
        .fileImporter(
            isPresented: $isImportingWorkspace,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else {
                    return
                }

                Task { @MainActor in
                    do {
                        let data = try Data(contentsOf: url)
                        let snapshot = try WorkspaceSnapshot.decode(from: data)
                        await model.applyWorkspaceSnapshot(snapshot)
                    } catch {
                        workspaceErrorMessage = error.localizedDescription
                    }
                }
            case .failure(let error):
                workspaceErrorMessage = error.localizedDescription
            }
        }
        .fileExporter(
            isPresented: $isExportingWorkspace,
            document: WorkspaceSnapshotDocument(snapshot: model.workspaceSnapshot()),
            contentType: .json,
            defaultFilename: "FlumeWorkspace"
        ) { result in
            if case .failure(let error) = result {
                workspaceErrorMessage = error.localizedDescription
            }
        }
        .alert(
            "Workspace Import/Export",
            isPresented: Binding(
                get: { workspaceErrorMessage != nil },
                set: { if !$0 { workspaceErrorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(workspaceErrorMessage ?? "")
        }
    }
}
