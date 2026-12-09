import AppKit
import SwiftUI

struct SidebarView: View {
    @ObservedObject var state: AppState
    @State private var hoveredSessionId: String?
    @State private var showWorkspacePopover = false

    var body: some View {
        VStack(spacing: 0) {
            // Brand Header (Double-click to toggle horizontal maximize)
            ZStack {
                TopBarDoubleClickDragView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 7) {
                    BrandLogoView(brand: state.currentBrand, size: 17)
                    AGYSparkWordmark(brand: state.currentBrand, fontSize: 15.5, showSparkleAccent: true)
                    Spacer()
                }
                .padding(.horizontal, 14)
            }
            .frame(height: 36)

            // Workspace Switcher + New Chat
            VStack(spacing: 9) {
                workspaceButton

                Button {
                    state.startNewConversation()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "plus.bubble.fill")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("新建对话")
                            .font(.system(size: 12.5, weight: .semibold))
                        Spacer()
                        Text("⌘N")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(DeskTheme.textTertiary)
                    }
                    .foregroundStyle(DeskTheme.textPrimary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(state.currentBrand.accentColor.opacity(0.18))
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .stroke(
                                        DeskTheme.specularStroke(tint: state.currentBrand.accentColor, topOpacity: 0.45, bottomOpacity: 0.14),
                                        lineWidth: 0.8
                                    )
                            )
                    )
                }
                .buttonStyle(.plain)
                .disabled(state.connectionState != .ready)

                // Session search field
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(DeskTheme.textTertiary)
                    TextField("搜索历史会话…", text: $state.sidebarSearchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(DeskTheme.textPrimary)
                    if !state.sidebarSearchText.isEmpty {
                        Button {
                            state.sidebarSearchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(DeskTheme.textTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white.opacity(0.045))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(DeskTheme.hairline, lineWidth: 0.7)
                        )
                )
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 10)

            // Section Header
            HStack {
                Text("历史会话")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DeskTheme.textTertiary)
                if !state.sessions.isEmpty {
                    Text("\(state.filteredSessions.count)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(DeskTheme.textTertiary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.white.opacity(0.06)))
                }
                Spacer()
                Button {
                    Task { await state.refreshSessionsList() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(DeskTheme.textTertiary)
                        .rotationEffect(.degrees(state.isLoadingSessions ? 360 : 0))
                        .animation(state.isLoadingSessions ? .linear(duration: 0.8).repeatForever(autoreverses: false) : .default, value: state.isLoadingSessions)
                }
                .buttonStyle(.plain)
                .help("刷新历史会话列表")
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 6)

            // Sessions List
            ScrollView {
                LazyVStack(spacing: 4) {
                    if state.filteredSessions.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "tray")
                                .font(.system(size: 18))
                                .foregroundStyle(DeskTheme.textTertiary)
                            Text(state.sidebarSearchText.isEmpty ? "暂无历史会话" : "没有匹配的会话")
                                .font(.system(size: 12))
                                .foregroundStyle(DeskTheme.textTertiary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 36)
                    } else {
                        ForEach(state.filteredSessions) { item in
                            sessionRow(item)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 12)
            }
            .frame(maxHeight: .infinity)

            Rectangle()
                .fill(DeskTheme.hairline)
                .frame(height: 0.7)

            // Footer: NotchIsland Linkage + CLI Version + Tier
            VStack(spacing: 8) {
                if state.isNotchIslandDetected {
                    HStack(spacing: 6) {
                        Image(systemName: state.notchSyncEnabled ? "sparkles.rectangle.stack.fill" : "sparkles.rectangle.stack")
                            .font(.system(size: 11))
                            .foregroundStyle(state.notchSyncEnabled ? DeskTheme.green : DeskTheme.textTertiary)
                        Text("NotchIsland 刘海联动")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(state.notchSyncEnabled ? DeskTheme.textSecondary : DeskTheme.textTertiary)
                        Spacer()
                        Toggle("", isOn: $state.notchSyncEnabled)
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .labelsHidden()
                    }
                    .help("同步当前会话状态与回复进度至 NotchIsland")
                }

                HStack(spacing: 6) {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 6.5, height: 6.5)
                    Text(state.agyVersion.isEmpty ? "agy CLI" : "agy \(state.agyVersion)")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(DeskTheme.textTertiary)
                    Spacer()
                    if let tier = state.tierName, !tier.isEmpty {
                        Text(tier)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(state.currentBrand.accentColor.opacity(0.95))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(state.currentBrand.accentColor.opacity(0.14)))
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .background(DeskTheme.sidebarBackground)
    }

    private var workspaceButton: some View {
        Button {
            showWorkspacePopover.toggle()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "folder.fill")
                    .font(.system(size: 12.5))
                    .foregroundStyle(state.currentBrand.accentColor)
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(state.currentWorkspaceDisplayName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(DeskTheme.textPrimary)
                        .lineLimit(1)
                    Text(abbreviatedPath(state.workingDirectory.path))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(DeskTheme.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(DeskTheme.textTertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .deskGlassCard(cornerRadius: 9)
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showWorkspacePopover, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 3) {
                Text("最近工作区")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DeskTheme.textTertiary)
                    .padding(.horizontal, 10)
                    .padding(.top, 4)
                    .padding(.bottom, 2)

                ForEach(state.recentWorkspaces, id: \.path) { dir in
                    let isCurrent = dir.standardizedFileURL == state.workingDirectory.standardizedFileURL
                    PopoverOptionRow(
                        title: dir.path == NSHomeDirectory() ? "~" : dir.lastPathComponent,
                        subtitle: abbreviatedPath(dir.path),
                        isSelected: isCurrent,
                        accentColor: state.currentBrand.accentColor
                    ) {
                        Image(systemName: "folder.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(isCurrent ? state.currentBrand.accentColor : DeskTheme.textTertiary)
                            .frame(width: 15)
                    } action: {
                        showWorkspacePopover = false
                        state.selectWorkingDirectory(dir)
                    }
                }

                Rectangle()
                    .fill(DeskTheme.hairline)
                    .frame(height: 0.7)
                    .padding(.vertical, 4)

                PopoverOptionRow(
                    title: "选择其他项目目录…",
                    isSelected: false,
                    accentColor: state.currentBrand.accentColor
                ) {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 11.5))
                        .foregroundStyle(DeskTheme.blue)
                        .frame(width: 15)
                } action: {
                    showWorkspacePopover = false
                    state.pickWorkingDirectory()
                }

                PopoverOptionRow(
                    title: "在 Finder 中打开当前目录",
                    isSelected: false,
                    accentColor: state.currentBrand.accentColor
                ) {
                    Image(systemName: "arrow.up.forward.app")
                        .font(.system(size: 11.5))
                        .foregroundStyle(DeskTheme.textSecondary)
                        .frame(width: 15)
                } action: {
                    showWorkspacePopover = false
                    NSWorkspace.shared.activateFileViewerSelecting([state.workingDirectory])
                }
            }
            .padding(8)
            .frame(width: 268)
            .background(DeskTheme.popoverSurface)
        }
    }

    private func sessionRow(_ item: ACPSessionSummary) -> some View {
        let isActive = item.sessionId == state.activeSessionId
        let isHovered = hoveredSessionId == item.sessionId

        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    if isActive && state.isStreaming {
                        Circle()
                            .fill(state.currentBrand.accentColor)
                            .frame(width: 6, height: 6)
                    }
                    Text(item.displayTitle)
                        .font(.system(size: 12.2, weight: isActive ? .semibold : .regular))
                        .foregroundStyle(isActive ? DeskTheme.textPrimary : DeskTheme.textSecondary)
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    Text(item.workspaceName)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(DeskTheme.textTertiary)
                        .lineLimit(1)
                    Text("·")
                        .font(.system(size: 10))
                        .foregroundStyle(DeskTheme.textTertiary)
                    Text(relativeDateText(item.updatedAt))
                        .font(.system(size: 10))
                        .foregroundStyle(DeskTheme.textTertiary)
                }
            }

            Spacer(minLength: 4)

            if isHovered {
                Button {
                    state.deleteSession(item)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 10.5))
                        .foregroundStyle(DeskTheme.textTertiary)
                        .padding(4)
                        .background(Circle().fill(Color.white.opacity(0.07)))
                }
                .buttonStyle(.plain)
                .help("删除此历史会话")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(
                    isActive
                        ? state.currentBrand.accentColor.opacity(0.14)
                        : (isHovered ? DeskTheme.cardFillHover : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(
                            isActive ? state.currentBrand.accentColor.opacity(0.32) : Color.clear,
                            lineWidth: 0.7
                        )
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            state.selectSession(item)
        }
        .onHover { inside in
            hoveredSessionId = inside ? item.sessionId : (hoveredSessionId == item.sessionId ? nil : hoveredSessionId)
        }
        .contextMenu {
            Button {
                state.selectSession(item)
            } label: {
                Label("继续此对话", systemImage: "arrow.uturn.right")
            }
            if !item.cwd.isEmpty && FileManager.default.fileExists(atPath: item.cwd) {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.cwd)])
                } label: {
                    Label("在 Finder 中打开目录", systemImage: "folder")
                }
            }
            Divider()
            Button(role: .destructive) {
                state.deleteSession(item)
            } label: {
                Label("删除会话", systemImage: "trash")
            }
        }
    }

    private var statusDotColor: Color {
        switch state.connectionState {
        case .ready: return DeskTheme.green
        case .checking, .connecting: return DeskTheme.amber
        case .missingCli, .needsLogin, .error: return DeskTheme.red
        }
    }

    private func abbreviatedPath(_ path: String) -> String {
        let home = NSHomeDirectory()
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    private func relativeDateText(_ date: Date) -> String {
        let elapsed = max(0, Int(Date().timeIntervalSince(date)))
        if elapsed < 60 { return "刚刚" }
        if elapsed < 3600 { return "\(elapsed / 60)分钟前" }
        if elapsed < 86_400 { return "\(elapsed / 3600)小时前" }
        let days = elapsed / 86_400
        if days < 30 { return "\(days)天前" }
        return "\(days / 30)个月前"
    }
}
