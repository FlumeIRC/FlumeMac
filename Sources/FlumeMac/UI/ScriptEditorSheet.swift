import Foundation
import FlumeKit
import SwiftUI
import UniformTypeIdentifiers

struct ScriptEditorSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.flumeTheme) private var theme
    @State private var drafts: [ScriptDraft]
    @State private var hookDrafts: [HookDraft]
    @State private var selection: ScriptDraft.ID?
    @State private var exportDocument = AutomationArchiveDocument(archive: AutomationArchive())
    @State private var isImporting = false
    @State private var isExporting = false
    @State private var importErrorMessage: String?

    init(scripts: [ScriptDefinition], hooks: [HookDefinition]) {
        let drafts = scripts.map(ScriptDraft.init)
        _drafts = State(initialValue: drafts)
        _hookDrafts = State(initialValue: hooks.map(HookDraft.init))
        _selection = State(initialValue: drafts.first?.id)
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            Divider().opacity(0.35)

            HStack(spacing: 0) {
                scriptList
                    .frame(width: 220)
                    .background(theme.sidebarTint.opacity(0.55))

                Divider().opacity(0.35)

                detail
                    .frame(minWidth: 560)
            }

            Divider().opacity(0.35)

            footer
        }
        .frame(width: 860, height: 620)
        .background(theme.transcriptTint.opacity(0.98))
        .fileImporter(
            isPresented: $isImporting,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            handleImport(result)
        }
        .fileExporter(
            isPresented: $isExporting,
            document: exportDocument,
            contentType: .json,
            defaultFilename: "FlumeAutomation"
        ) { result in
            if case .failure(let error) = result {
                importErrorMessage = error.localizedDescription
            }
        }
        .alert(
            "Import Failed",
            isPresented: Binding(
                get: { importErrorMessage != nil },
                set: { if !$0 { importErrorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importErrorMessage ?? "")
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Filters & Hooks")
                    .font(.system(size: 20, weight: .semibold))
                Text("\(drafts.filter(\.isEnabled).count) filters, \(hookDrafts.filter(\.isEnabled).count) hooks enabled")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                addScript()
            } label: {
                Label("Add", systemImage: "plus")
            }
            .buttonStyle(.borderless)

            Button {
                isImporting = true
            } label: {
                Label("Import", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(.borderless)

            Button {
                prepareExport()
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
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

    private var scriptList: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(drafts) { draft in
                        Button {
                            selection = draft.id
                        } label: {
                            HStack(spacing: 9) {
                                Circle()
                                    .fill(draft.isEnabled ? .green : .secondary)
                                    .frame(width: 7, height: 7)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(draft.name.isEmpty ? "Untitled Script" : draft.name)
                                        .font(.system(size: 13, weight: .medium))
                                        .lineLimit(1)
                                    Text("\(draft.rules.count) rules")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }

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
                deleteSelectedScript()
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
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    ScriptDetailEditor(draft: $drafts[index], networks: model.networks)
                    ScriptKeychainSecretEditor()
                    ScriptPermissionSummary(draft: drafts[index], networkName: permissionNetworkName(for: drafts[index]))
                    HookDefinitionsEditor(hooks: $hookDrafts)
                }
                .padding(18)
            }
        } else {
            ScrollView {
                HookDefinitionsEditor(hooks: $hookDrafts)
                    .padding(18)
            }
        }
    }

    private var footer: some View {
        HStack {
            Button("Cancel") {
                dismiss()
            }

            Spacer()

            Button {
                model.saveAutomation(scripts: drafts.map(\.definition), hooks: hookDrafts.map(\.definition))
                dismiss()
            } label: {
                Label("Save Rules", systemImage: "checkmark")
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

    private func addScript() {
        let draft = ScriptDraft(name: "New Filter", isEnabled: true)
        drafts.append(draft)
        selection = draft.id
    }

    private func deleteSelectedScript() {
        guard let selection else {
            return
        }

        drafts.removeAll { $0.id == selection }
        self.selection = drafts.first?.id
    }

    private func prepareExport() {
        exportDocument = AutomationArchiveDocument(
            archive: AutomationArchive(
                scripts: drafts.map(\.definition),
                hooks: hookDrafts.map(\.definition)
            )
        )
        isExporting = true
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else {
                throw CocoaError(.fileReadNoSuchFile)
            }
            let data = try Data(contentsOf: url)
            let archive = try JSONDecoder.scriptAutomation.decode(AutomationArchive.self, from: data)
            drafts = archive.scripts.map(ScriptDraft.init)
            hookDrafts = archive.hooks.map(HookDraft.init)
            selection = drafts.first?.id
        } catch {
            importErrorMessage = error.localizedDescription
        }
    }

    private func permissionNetworkName(for draft: ScriptDraft) -> String {
        switch draft.scope {
        case .global:
            "All networks"
        case .channel(let networkID, _):
            model.networks.first { $0.id == networkID }?.name ?? "Selected network"
        }
    }
}

private struct ScriptDetailEditor: View {
    @Binding var draft: ScriptDraft
    var networks: [IRCNetwork]
    @Environment(\.flumeTheme) private var theme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    TextField("Script name", text: $draft.name)
                        .font(.system(size: 18, weight: .semibold))
                        .textFieldStyle(.plain)

                    Toggle("Enabled", isOn: $draft.isEnabled)
                        .toggleStyle(.switch)
                }

                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel("Scope")
                    Picker("Apply Filter", selection: $draft.scope) {
                        Text("All Networks and Channels")
                            .tag(ScriptScope.global)

                        ForEach(networks) { network in
                            ForEach(network.buffers.filter { $0.kind == .channel }) { buffer in
                                Text("\(network.name) — \(buffer.name)")
                                    .tag(ScriptScope.channel(networkID: network.id, bufferID: buffer.id))
                            }
                        }
                    }
                    .pickerStyle(.menu)
                }

                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel("Events")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 118), spacing: 8)], spacing: 8) {
                        ForEach(ScriptEventKind.allCases, id: \.self) { eventKind in
                            Toggle(eventKind.title, isOn: eventBinding(eventKind))
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel("Keychain Access")
                    TextField("Allowed secrets, comma-separated", text: $draft.allowedKeychainSecretsText, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(1...3)
                    Text("Scripts can only read named script secrets listed here. IRC server and SASL passwords are not exposed automatically.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        SectionLabel("Rules")
                        Spacer()
                        Button {
                            draft.rules.append(ScriptRuleDraft())
                        } label: {
                            Label("Add Rule", systemImage: "plus")
                        }
                        .buttonStyle(.borderless)
                    }

                    ForEach($draft.rules) { $rule in
                        ScriptRuleEditor(rule: $rule) {
                            draft.rules.removeAll { $0.id == rule.id }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        SectionLabel("Source")
                        Spacer()
                        Menu {
                            ForEach(ScriptExample.allCases, id: \.self) { example in
                                Button(example.title) {
                                    draft.source = example.source
                                    draft.subscribedEvents = example.events
                                    if !example.allowedKeychainSecrets.isEmpty {
                                        draft.allowedKeychainSecretsText = example.allowedKeychainSecrets.sorted().joined(separator: ", ")
                                    }
                                }
                            }
                        } label: {
                            Label("Insert Example", systemImage: "doc.badge.plus")
                        }
                        .menuStyle(.borderlessButton)
                    }
                    TextEditor(text: $draft.source)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(minHeight: 120)
                        .scrollContentBackground(.hidden)
                        .background(.black.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))

                    ScriptAPIReference()
                }
            }
        }
    }

    private func eventBinding(_ eventKind: ScriptEventKind) -> Binding<Bool> {
        Binding {
            draft.subscribedEvents.contains(eventKind)
        } set: { isEnabled in
            if isEnabled {
                draft.subscribedEvents.insert(eventKind)
            } else {
                draft.subscribedEvents.remove(eventKind)
            }
        }
    }
}

private struct ScriptAPIReference: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("API")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            Text("""
            on("privmsg", event => { ... }) or on(["privmsg", "notice"], event => { ... })
            event fields: kind, network, buffer, sender, text, timestamp
            actions: event.drop(), event.highlight(), event.reply(text), event.command(rawIRC)
            utilities: console.log(value), keychain.get(name)
            """)
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
        }
        .padding(10)
        .background(.black.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }
}

private enum ScriptExample: String, CaseIterable {
    case quietNickServ
    case highlightKeyword
    case keychainToken
    case autoReply

    var title: String {
        switch self {
        case .quietNickServ:
            "Drop NickServ Notice"
        case .highlightKeyword:
            "Highlight Keyword"
        case .keychainToken:
            "Use Keychain Secret"
        case .autoReply:
            "Auto Reply"
        }
    }

    var events: Set<ScriptEventKind> {
        switch self {
        case .quietNickServ:
            [.notice]
        case .highlightKeyword, .keychainToken, .autoReply:
            [.privmsg]
        }
    }

    var allowedKeychainSecrets: Set<String> {
        switch self {
        case .keychainToken:
            ["api-token"]
        default:
            []
        }
    }

    var source: String {
        switch self {
        case .quietNickServ:
            """
            on("notice", event => {
              if (event.sender == "NickServ" && event.text.indexOf("registered") >= 0) {
                event.drop()
              }
            })
            """
        case .highlightKeyword:
            """
            on("privmsg", event => {
              if (event.text.toLowerCase().indexOf("flume") >= 0) {
                console.log("highlighted " + event.sender + " in " + event.buffer)
                event.highlight()
              }
            })
            """
        case .keychainToken:
            """
            on("privmsg", event => {
              const token = keychain.get("api-token")
              if (!token) {
                console.log("Missing api-token")
                return
              }
              console.log("Loaded api-token for external service auth")
            })
            """
        case .autoReply:
            """
            on("privmsg", event => {
              if (event.text == "!ping") {
                event.reply("pong")
              }
            })
            """
        }
    }
}

private struct ScriptRuleEditor: View {
    @Binding var rule: ScriptRuleDraft
    var onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Picker("Match", selection: $rule.matchKind) {
                    ForEach(ScriptMatchDraftKind.allCases, id: \.self) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .labelsHidden()
                .frame(width: 140)

                matchControl

                Picker("Action", selection: $rule.actionKind) {
                    ForEach(ScriptActionDraftKind.allCases, id: \.self) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .labelsHidden()
                .frame(width: 150)

                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("Delete rule")
            }

            if rule.actionKind == .runHook {
                TextField("Hook name", text: $rule.hookName)
                    .textFieldStyle(.roundedBorder)
            }
        }
        .padding(12)
        .background(.black.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private var matchControl: some View {
        switch rule.matchKind {
        case .contains, .prefix:
            TextField("Text", text: $rule.matchValue)
                .textFieldStyle(.roundedBorder)
        case .eventKind:
            Picker("Event", selection: $rule.eventKind) {
                ForEach(ScriptEventKind.allCases, id: \.self) { eventKind in
                    Text(eventKind.title).tag(eventKind)
                }
            }
            .labelsHidden()
        }
    }
}

private struct ScriptKeychainSecretEditor: View {
    @EnvironmentObject private var model: AppModel
    @State private var name = ""
    @State private var value = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Script Keychain Secrets")
            Text("Store API tokens or service passwords for scripts. Secret values are saved to Keychain and are not written to workspace JSON.")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                TextField("Secret name", text: $name)
                    .textFieldStyle(.roundedBorder)

                SecureField("Secret value", text: $value)
                    .textFieldStyle(.roundedBorder)

                Button {
                    model.saveScriptSecret(name: name, value: value)
                    value = ""
                } label: {
                    Label("Save", systemImage: "key")
                }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button(role: .destructive) {
                    model.deleteScriptSecret(name: name)
                    value = ""
                } label: {
                    Image(systemName: "trash")
                }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}

private struct ScriptPermissionSummary: View {
    var draft: ScriptDraft
    var networkName: String

    private var allowedSecrets: [String] {
        draft.definition.allowedKeychainSecrets.sorted()
    }

    private var eventNames: String {
        draft.subscribedEvents.map(\.title).sorted().joined(separator: ", ")
    }

    private var scopeText: String {
        switch draft.scope {
        case .global:
            "Global"
        case .channel:
            "Channel-specific"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Permission Review")
            Text("This script runs in \(networkName) and only gets the capabilities listed here.")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(alignment: .top, spacing: 10) {
                permissionChip(label: "Scope", value: scopeText)
                permissionChip(label: "Events", value: eventNames)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Keychain access")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                if allowedSecrets.isEmpty {
                    Text("No script secrets are granted.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 6) {
                        ForEach(allowedSecrets, id: \.self) { secret in
                            Text(secret)
                                .font(.system(size: 11, weight: .semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(.black.opacity(0.18), in: Capsule())
                        }
                    }
                }

                Text("IRC server passwords and SASL credentials stay isolated from scripts.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.black.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
    }

    private func permissionChip(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.black.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct HookDefinitionsEditor: View {
    @Binding var hooks: [HookDraft]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel("Hook Commands")
                Spacer()
                Button {
                    hooks.append(HookDraft(name: "new-hook", isEnabled: true, commandTemplate: "NOTICE {sender} :Matched {kind}: {text}"))
                } label: {
                    Label("Add Hook", systemImage: "plus")
                }
                .buttonStyle(.borderless)
            }

            Text("Hook command templates are raw IRC commands. Available placeholders: {network}, {buffer}, {kind}, {sender}, {text}, {account}, {timestamp}.")
                .font(.caption)
                .foregroundStyle(.secondary)

            ForEach($hooks) { $hook in
                HookDefinitionEditor(hook: $hook) {
                    hooks.removeAll { $0.id == hook.id }
                }
            }
        }
    }
}

private struct HookDefinitionEditor: View {
    @Binding var hook: HookDraft
    var onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                TextField("Hook name", text: $hook.name)
                    .textFieldStyle(.roundedBorder)

                Toggle("Enabled", isOn: $hook.isEnabled)

                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("Delete hook")
            }

            TextField("Raw IRC command template", text: $hook.commandTemplate, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(1...3)
                .font(.system(size: 12, design: .monospaced))
        }
        .padding(12)
        .background(.black.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct ScriptDraft: Identifiable, Equatable {
    var id: UUID
    var name: String
    var isEnabled: Bool
    var subscribedEvents: Set<ScriptEventKind>
    var rules: [ScriptRuleDraft]
    var source: String
    var scope: ScriptScope
    var allowedKeychainSecretsText: String

    init(
        id: UUID = UUID(),
        name: String,
        isEnabled: Bool,
        subscribedEvents: Set<ScriptEventKind> = Set(ScriptEventKind.allCases),
        rules: [ScriptRuleDraft] = [ScriptRuleDraft()],
        source: String = "",
        scope: ScriptScope = .global,
        allowedKeychainSecrets: Set<String> = []
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.subscribedEvents = subscribedEvents
        self.rules = rules
        self.source = source
        self.scope = scope
        allowedKeychainSecretsText = allowedKeychainSecrets.sorted().joined(separator: ", ")
    }

    init(_ definition: ScriptDefinition) {
        id = definition.id
        name = definition.name
        isEnabled = definition.isEnabled
        subscribedEvents = definition.subscribedEvents
        rules = definition.rules.map(ScriptRuleDraft.init)
        source = definition.source
        scope = definition.scope
        allowedKeychainSecretsText = definition.allowedKeychainSecrets.sorted().joined(separator: ", ")
    }

    var definition: ScriptDefinition {
        ScriptDefinition(
            id: id,
            name: name.isEmpty ? "Untitled Script" : name,
            isEnabled: isEnabled,
            subscribedEvents: subscribedEvents,
            rules: rules.map(\.rule),
            source: source,
            scope: scope,
            allowedKeychainSecrets: ScriptDefinition.normalizedSecretNames(
                allowedKeychainSecretsText.split(separator: ",").map(String.init)
            )
        )
    }
}

private struct HookDraft: Identifiable, Equatable {
    var id: UUID
    var name: String
    var isEnabled: Bool
    var commandTemplate: String

    init(id: UUID = UUID(), name: String, isEnabled: Bool, commandTemplate: String) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.commandTemplate = commandTemplate
    }

    init(_ definition: HookDefinition) {
        id = definition.id
        name = definition.name
        isEnabled = definition.isEnabled
        commandTemplate = definition.commandTemplate
    }

    var definition: HookDefinition {
        HookDefinition(
            id: id,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "unnamed-hook" : name,
            isEnabled: isEnabled,
            commandTemplate: commandTemplate
        )
    }
}

private struct AutomationArchiveDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    var archive: AutomationArchive

    init(archive: AutomationArchive) {
        self.archive = archive
    }

    init(configuration: ReadConfiguration) throws {
        let data = configuration.file.regularFileContents ?? Data()
        archive = try JSONDecoder.scriptAutomation.decode(AutomationArchive.self, from: data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let data = try JSONEncoder.scriptAutomation.encode(archive)
        return .init(regularFileWithContents: data)
    }
}

private struct ScriptRuleDraft: Identifiable, Equatable {
    var id: UUID
    var matchKind: ScriptMatchDraftKind
    var matchValue: String
    var eventKind: ScriptEventKind
    var actionKind: ScriptActionDraftKind
    var hookName: String

    init(
        id: UUID = UUID(),
        matchKind: ScriptMatchDraftKind = .contains,
        matchValue: String = "",
        eventKind: ScriptEventKind = .privmsg,
        actionKind: ScriptActionDraftKind = .highlight,
        hookName: String = ""
    ) {
        self.id = id
        self.matchKind = matchKind
        self.matchValue = matchValue
        self.eventKind = eventKind
        self.actionKind = actionKind
        self.hookName = hookName
    }

    init(_ rule: ScriptRule) {
        id = rule.id
        switch rule.match {
        case .contains(let value):
            matchKind = .contains
            matchValue = value
            eventKind = .privmsg
        case .prefix(let value):
            matchKind = .prefix
            matchValue = value
            eventKind = .privmsg
        case .eventKind(let kind):
            matchKind = .eventKind
            matchValue = ""
            eventKind = kind
        }

        switch rule.action {
        case .drop:
            actionKind = .drop
            hookName = ""
        case .highlight:
            actionKind = .highlight
            hookName = ""
        case .routeToConsole:
            actionKind = .routeToConsole
            hookName = ""
        case .runHook(let hook):
            actionKind = .runHook
            hookName = hook
        }
    }

    var rule: ScriptRule {
        ScriptRule(id: id, match: match, action: action)
    }

    private var match: ScriptMatch {
        switch matchKind {
        case .contains:
            .contains(matchValue)
        case .prefix:
            .prefix(matchValue)
        case .eventKind:
            .eventKind(eventKind)
        }
    }

    private var action: ScriptAction {
        switch actionKind {
        case .drop:
            .drop
        case .highlight:
            .highlight
        case .routeToConsole:
            .routeToConsole
        case .runHook:
            .runHook(hookName.isEmpty ? "default" : hookName)
        }
    }
}

private enum ScriptMatchDraftKind: String, CaseIterable {
    case contains
    case prefix
    case eventKind

    var title: String {
        switch self {
        case .contains: "Contains"
        case .prefix: "Starts With"
        case .eventKind: "Event Is"
        }
    }
}

private enum ScriptActionDraftKind: String, CaseIterable {
    case drop
    case highlight
    case routeToConsole
    case runHook

    var title: String {
        switch self {
        case .drop: "Drop"
        case .highlight: "Highlight"
        case .routeToConsole: "Route"
        case .runHook: "Run Hook"
        }
    }
}

private extension ScriptEventKind {
    var title: String {
        switch self {
        case .privmsg: "Messages"
        case .notice: "Notices"
        case .serverNotice: "Server"
        case .invite: "Invites"
        case .action: "Actions"
        case .join: "Joins"
        case .part: "Parts"
        case .quit: "Quits"
        }
    }
}

private extension JSONDecoder {
    static var scriptAutomation: JSONDecoder {
        JSONDecoder()
    }
}

private extension JSONEncoder {
    static var scriptAutomation: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}
