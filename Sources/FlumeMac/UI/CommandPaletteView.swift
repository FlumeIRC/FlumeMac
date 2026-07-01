import SwiftUI

struct CommandPaletteView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.flumeTheme) private var theme
    @State private var query = ""

    private var filteredItems: [CommandPaletteItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return model.paletteItems
        }

        return model.paletteItems.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed) ||
            $0.subtitle.localizedCaseInsensitiveContains(trimmed)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)

                TextField("Command, server, buffer, or alias", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 18, weight: .medium))
                    .onSubmit {
                        run(filteredItems.first)
                    }
            }
            .padding(16)

            Divider().opacity(0.35)

            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(filteredItems) { item in
                        Button {
                            run(item)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: item.systemImage)
                                    .frame(width: 22)
                                    .foregroundStyle(theme.accent)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.system(size: 13, weight: .medium))
                                        .lineLimit(1)
                                    if !item.subtitle.isEmpty {
                                        Text(item.subtitle)
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }

                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(8)
            }
            .frame(height: 360)
        }
        .frame(width: 560)
        .background(theme.transcriptTint.opacity(0.98))
    }

    private func run(_ item: CommandPaletteItem?) {
        guard let item else {
            return
        }

        dismiss()
        DispatchQueue.main.async {
            item.action()
        }
    }
}
