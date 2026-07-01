import SwiftUI

struct ThemeEditorSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.flumeTheme) private var theme
    @State private var drafts: [ThemeDraft]
    @State private var selection: ThemeDraft.ID?

    init(customThemes: [CustomFlumeTheme], selectedTheme: FlumeTheme) {
        var drafts = customThemes.map(ThemeDraft.init)
        if drafts.isEmpty {
            drafts.append(ThemeDraft(theme: selectedTheme, name: "\(selectedTheme.name) Custom"))
        }
        _drafts = State(initialValue: drafts)
        _selection = State(initialValue: drafts.first?.id)
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            Divider().opacity(0.35)

            HStack(spacing: 0) {
                themeList
                    .frame(width: 230)
                    .background(theme.sidebarTint.opacity(0.56))

                Divider().opacity(0.35)

                detail
                    .frame(minWidth: 500)
            }

            Divider().opacity(0.35)

            footer
        }
        .frame(width: 780, height: 560)
        .background(theme.transcriptTint.opacity(0.98))
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Theme Editor")
                    .font(.system(size: 20, weight: .semibold))
                Text("\(drafts.count) custom themes")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Menu {
                ForEach(model.allThemes) { sourceTheme in
                    Button(sourceTheme.name) {
                        addTheme(from: sourceTheme)
                    }
                }
            } label: {
                Label("Duplicate", systemImage: "plus.square.on.square")
            }
            .buttonStyle(.borderless)

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .help("Close")
        }
        .padding(20)
    }

    private var themeList: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(spacing: 5) {
                    ForEach(drafts) { draft in
                        Button {
                            selection = draft.id
                        } label: {
                            HStack(spacing: 10) {
                                HStack(spacing: 2) {
                                    Circle().fill(draft.accent).frame(width: 12, height: 12)
                                    Circle().fill(draft.sidebarTint).frame(width: 12, height: 12)
                                    Circle().fill(draft.transcriptTint).frame(width: 12, height: 12)
                                }

                                Text(draft.name.isEmpty ? "Untitled Theme" : draft.name)
                                    .font(.system(size: 13, weight: .medium))
                                    .lineLimit(1)

                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 9)
                            .background(selection == draft.id ? theme.accent.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(10)
            }

            Divider().opacity(0.25)

            Button(role: .destructive) {
                deleteSelectedTheme()
            } label: {
                Label("Delete", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderless)
            .disabled(selection == nil)
            .padding(12)
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let index = selectedIndex {
            ThemeDetailEditor(draft: $drafts[index])
                .padding(20)
        } else {
            ContentUnavailableView("No Theme Selected", systemImage: "paintpalette")
        }
    }

    private var footer: some View {
        HStack {
            Button("Cancel") {
                dismiss()
            }

            Spacer()

            Button {
                model.saveCustomThemes(drafts.map(\.customTheme), selectedThemeID: selection)
                dismiss()
            } label: {
                Label("Save Themes", systemImage: "checkmark")
            }
            .keyboardShortcut(.return, modifiers: .command)
        }
        .padding(20)
    }

    private var selectedIndex: Int? {
        guard let selection else {
            return nil
        }
        return drafts.firstIndex { $0.id == selection }
    }

    private func addTheme(from sourceTheme: FlumeTheme) {
        let draft = ThemeDraft(theme: sourceTheme, name: "\(sourceTheme.name) Copy")
        drafts.append(draft)
        selection = draft.id
    }

    private func deleteSelectedTheme() {
        guard let selection else {
            return
        }
        drafts.removeAll { $0.id == selection }
        self.selection = drafts.first?.id
    }
}

private struct ThemeDetailEditor: View {
    @Binding var draft: ThemeDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            TextField("Theme name", text: $draft.name)
                .font(.system(size: 20, weight: .semibold))
                .textFieldStyle(.plain)

            HStack(spacing: 16) {
                ThemePreview(draft: draft)
                    .frame(width: 220, height: 230)

                VStack(alignment: .leading, spacing: 12) {
                    ColorPicker("Accent", selection: $draft.accent, supportsOpacity: false)
                    ColorPicker("Sidebar", selection: $draft.sidebarTint, supportsOpacity: false)
                    ColorPicker("Transcript", selection: $draft.transcriptTint, supportsOpacity: false)
                    ColorPicker("Mention", selection: $draft.mentionTint, supportsOpacity: false)
                }
                .font(.system(size: 13, weight: .medium))
            }

            Text("Custom themes are stored with the workspace and appear beside presets in the theme picker.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()
        }
    }
}

private struct ThemePreview: View {
    var draft: ThemeDraft

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    Capsule().fill(draft.accent).frame(width: 72, height: 8)
                    Capsule().fill(.white.opacity(0.35)).frame(width: 96, height: 7)
                    Capsule().fill(.white.opacity(0.22)).frame(width: 58, height: 7)
                }
                .padding(14)
                .frame(width: 92)
                .frame(maxHeight: .infinity, alignment: .topLeading)
                .background(draft.sidebarTint)

                VStack(alignment: .leading, spacing: 9) {
                    Text(draft.name.isEmpty ? "Theme" : draft.name)
                        .font(.system(size: 14, weight: .semibold))
                    Capsule().fill(.white.opacity(0.24)).frame(width: 108, height: 8)
                    Capsule().fill(draft.mentionTint.opacity(0.75)).frame(width: 142, height: 10)
                    Capsule().fill(.white.opacity(0.16)).frame(width: 124, height: 8)
                }
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(draft.transcriptTint)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(.white.opacity(0.12))
        }
    }
}

private struct ThemeDraft: Identifiable, Equatable {
    var id: String
    var name: String
    var accent: Color
    var sidebarTint: Color
    var transcriptTint: Color
    var mentionTint: Color

    init(_ customTheme: CustomFlumeTheme) {
        id = customTheme.id
        name = customTheme.name
        accent = customTheme.accent.color
        sidebarTint = customTheme.sidebarTint.color
        transcriptTint = customTheme.transcriptTint.color
        mentionTint = customTheme.mentionTint.color
    }

    init(theme: FlumeTheme, name: String) {
        id = "custom-\(UUID().uuidString)"
        self.name = name
        accent = theme.accent
        sidebarTint = theme.sidebarTint
        transcriptTint = theme.transcriptTint
        mentionTint = theme.mentionTint
    }

    var customTheme: CustomFlumeTheme {
        CustomFlumeTheme(
            id: id,
            name: name.isEmpty ? "Untitled Theme" : name,
            accent: ThemeColor(accent),
            sidebarTint: ThemeColor(sidebarTint),
            transcriptTint: ThemeColor(transcriptTint),
            mentionTint: ThemeColor(mentionTint)
        )
    }
}
