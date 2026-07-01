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

    var body: some View {
        HStack(spacing: 0) {
            if model.workspaceLayout.presentation != .focus, model.workspaceLayout.showsNetworks {
                NetworkSidebar()
                    .frame(width: CGFloat(model.workspaceLayout.networkColumnWidth))
                    .background(theme.sidebarTint.opacity(0.72))

                PaneResizeHandle(width: $model.workspaceLayout.networkColumnWidth, range: 168...320)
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
    }
}

private struct CompactWorkspaceView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationSplitView {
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
