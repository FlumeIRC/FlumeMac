import SwiftUI

struct IRCWorkspaceView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.flumeTheme) private var theme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        ZStack {
            #if os(macOS)
            VisualEffectView(material: .hudWindow, blendingMode: .behindWindow)
                .ignoresSafeArea()
            #else
            theme.transcriptTint
                .ignoresSafeArea()
            #endif

            if usesCompactPresentation {
                CompactWorkspaceView()
            } else {
                FlexibleWorkspaceView()
            }
        }
        .tint(theme.accent)
    }

    private var usesCompactPresentation: Bool {
        model.workspaceLayout.presentation == .compact || horizontalSizeClass == .compact
    }
}

private struct FlexibleWorkspaceView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.flumeTheme) private var theme
    @State private var showsAutoHiddenNetworkPane = false
    @State private var networkPaneDismissTask: Task<Void, Never>?
    @State private var isHoveringRevealArea = false

    var body: some View {
        ZStack(alignment: .leading) {
            HStack(spacing: 0) {
                if showsInlineNetworkPane {
                    networkPane
                }

                if model.workspaceLayout.presentation != .focus, model.workspaceLayout.showsBuffers {
                    ChannelSidebar()
                        .frame(width: CGFloat(model.workspaceLayout.bufferColumnWidth))
                        .background(theme.sidebarTint.opacity(0.48))

                    PaneResizeHandle(width: $model.workspaceLayout.bufferColumnWidth, range: 180...340)
                }

                TranscriptPane()
                    .frame(minWidth: 430)

                if model.workspaceLayout.showsMembers, model.workspaceLayout.presentation == .expanded {
                    PaneResizeHandle(width: $model.workspaceLayout.memberColumnWidth, range: 150...280)

                    MemberList()
                        .frame(width: CGFloat(model.workspaceLayout.memberColumnWidth))
                        .background(theme.sidebarTint.opacity(0.32))
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if usesAutoHideNetworkPane, showsAutoHiddenNetworkPane {
                    dismissAutoHiddenNetworkPane()
                }
            }

            if shouldShowEdgeRecoveryControl {
                autoHideRevealArea

                if showsAutoHiddenNetworkPane {
                    networkPane
                        .background(.ultraThinMaterial)
                        .shadow(color: .black.opacity(0.35), radius: 18, x: 8)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                        .zIndex(2)
                        .onHover { isInside in
                            if isInside {
                                revealAutoHiddenNetworkPane()
                            } else {
                                scheduleNetworkPaneDismissal()
                            }
                        }
                }
            }
        }
        .onChange(of: model.workspaceLayout.networkPaneMode) { _, mode in
            networkPaneDismissTask?.cancel()
            if mode != .autoHide {
                showsAutoHiddenNetworkPane = false
            }
        }
        .onDisappear {
            networkPaneDismissTask?.cancel()
        }
    }

    private var showsInlineNetworkPane: Bool {
        model.workspaceLayout.presentation != .focus
            && model.workspaceLayout.networkPaneMode == .visible
    }

    private var usesAutoHideNetworkPane: Bool {
        model.workspaceLayout.networkPaneMode == .autoHide
    }

    private var shouldShowEdgeRecoveryControl: Bool {
        model.workspaceLayout.presentation != .focus
            && model.workspaceLayout.networkPaneMode != .visible
    }

    private var networkPane: some View {
        HStack(spacing: 0) {
            NetworkSidebar()
                .frame(width: CGFloat(model.workspaceLayout.networkColumnWidth))
                .background(theme.sidebarTint.opacity(0.92))

            PaneResizeHandle(width: $model.workspaceLayout.networkColumnWidth, range: 168...320)
        }
    }

    private var autoHideRevealArea: some View {
        ZStack(alignment: .leading) {
            Rectangle()
                .fill(.clear)
                .frame(width: 28)
                .contentShape(Rectangle())

            Button {
                revealOrRestoreNetworkPane()
            } label: {
                Image(systemName: model.workspaceLayout.networkPaneMode == .autoHide ? "sidebar.left" : "sidebar.left")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.accent)
                    .frame(width: 24, height: 52)
                    .background(
                        Capsule()
                            .fill(theme.sidebarTint.opacity(isHoveringRevealArea ? 0.82 : 0.58))
                            .overlay {
                                Capsule()
                                    .stroke(theme.accent.opacity(isHoveringRevealArea ? 0.45 : 0.22), lineWidth: 1)
                            }
                    )
                    .shadow(color: .black.opacity(0.22), radius: 8, x: 2, y: 0)
            }
            .buttonStyle(.plain)
            .padding(.leading, 3)
            .opacity(isHoveringRevealArea || model.workspaceLayout.networkPaneMode == .hidden ? 1 : 0.72)
        }
        .frame(width: 32)
        .frame(maxHeight: .infinity, alignment: .leading)
        .zIndex(3)
        .onHover { isInside in
            isHoveringRevealArea = isInside
            if usesAutoHideNetworkPane {
                if isInside {
                    revealAutoHiddenNetworkPane()
                } else {
                    scheduleNetworkPaneDismissal()
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Show Network Pane")
        .accessibilityAddTraits(.isButton)
    }

    private func revealOrRestoreNetworkPane() {
        if usesAutoHideNetworkPane {
            revealAutoHiddenNetworkPane()
        } else {
            withAnimation(.easeOut(duration: 0.18)) {
                model.workspaceLayout.networkPaneMode = .visible
            }
        }
    }

    private func revealAutoHiddenNetworkPane() {
        networkPaneDismissTask?.cancel()
        withAnimation(.easeOut(duration: 0.18)) {
            showsAutoHiddenNetworkPane = true
        }
    }

    private func scheduleNetworkPaneDismissal() {
        networkPaneDismissTask?.cancel()
        networkPaneDismissTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else {
                return
            }

            withAnimation(.easeIn(duration: 0.16)) {
                showsAutoHiddenNetworkPane = false
            }
        }
    }

    private func dismissAutoHiddenNetworkPane() {
        networkPaneDismissTask?.cancel()
        withAnimation(.easeIn(duration: 0.16)) {
            showsAutoHiddenNetworkPane = false
        }
    }
}

private struct CompactWorkspaceView: View {
    @EnvironmentObject private var model: AppModel
    @State private var columnVisibility: NavigationSplitViewVisibility = .automatic

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            NetworkSidebar()
                .navigationSplitViewColumnWidth(min: 168, ideal: CGFloat(model.workspaceLayout.networkColumnWidth), max: 320)
        } content: {
            ChannelSidebar()
                .navigationSplitViewColumnWidth(min: 180, ideal: CGFloat(model.workspaceLayout.bufferColumnWidth), max: 340)
        } detail: {
            TranscriptPane()
                .safeAreaInset(edge: .trailing, spacing: 0) {
                    if model.workspaceLayout.showsMembers {
                        MemberList()
                            .frame(width: CGFloat(min(model.workspaceLayout.memberColumnWidth, 220)))
                            .background(.black.opacity(0.10))
                    }
                }
        }
        .navigationSplitViewStyle(.balanced)
        .onAppear {
            syncColumnVisibility()
        }
        .onChange(of: model.workspaceLayout.presentation) { _, _ in
            syncColumnVisibility()
        }
        .onChange(of: model.workspaceLayout.networkPaneMode) { _, _ in
            syncColumnVisibility()
        }
        .onChange(of: model.workspaceLayout.showsBuffers) { _, _ in
            syncColumnVisibility()
        }
    }

    private func syncColumnVisibility() {
        switch model.workspaceLayout.presentation {
        case .focus:
            columnVisibility = .detailOnly
        case .expanded:
            if !model.workspaceLayout.showsBuffers {
                columnVisibility = .detailOnly
            } else if model.workspaceLayout.networkPaneMode == .hidden {
                columnVisibility = .doubleColumn
            } else {
                columnVisibility = .all
            }
        case .compact:
            if !model.workspaceLayout.showsBuffers {
                columnVisibility = .detailOnly
            } else if model.workspaceLayout.networkPaneMode == .hidden {
                columnVisibility = .doubleColumn
            } else {
                columnVisibility = .automatic
            }
        }
    }
}

private struct PaneResizeHandle: View {
    @Binding var width: Double
    var range: ClosedRange<Double>
    @Environment(\.flumeTheme) private var theme
    @State private var startingWidth: Double?
    @State private var isHovering = false

    var body: some View {
        Rectangle()
            .fill(isHovering ? theme.accent.opacity(0.45) : .white.opacity(0.16))
            .frame(width: 5)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        let baseWidth = startingWidth ?? width
                        startingWidth = baseWidth
                        width = min(max(baseWidth + Double(value.translation.width), range.lowerBound), range.upperBound)
                    }
                    .onEnded { _ in
                        startingWidth = nil
                    }
            )
            #if os(macOS)
            .onHover { isHovering = $0 }
            #endif
            .accessibilityLabel("Resize pane")
    }
}
