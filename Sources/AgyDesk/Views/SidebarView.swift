import AppKit
import SwiftUI

struct SidebarView: View {
    @ObservedObject var state: AppState
    let onToggleSidebar: () -> Void
    @State private var hoveredSessionId: String?
    @State private var showWorkspacePopover = false
    @State private var filterCurrentWorkspaceOnly = false

    private var displayedSessions: [ACPSessionSummary] {
        let base = state.filteredSessions
        guard filterCurrentWorkspaceOnly else { return base }
        let currentPath = state.workingDirectory.standardizedFileURL.path
        return base.filter { URL(fileURLWithPath: $0.cwd).standardizedFileURL.path == currentPath }
    }

    private var groupedSessions: [(title: String, items: [ACPSessionSummary])] {
        let cal = Calendar.current
        var today: [ACPSessionSummary] = []
        var yesterday: [ACPSessionSummary] = []
        var older: [ACPSessionSummary] = []

        for item in displayedSessions {
            if cal.isDateInToday(item.updatedAt) {
                today.append(item)
            } else if cal.isDateInYesterday(item.updatedAt) {
                yesterday.append(item)
            } else {
                older.append(item)
            }
        }

        var result: [(String, [ACPSessionSummary])] = []
        if !today.isEmpty { result.append(("今天", today)) }
        if !yesterday.isEmpty { result.append(("昨天", yesterday)) }
        if !older.isEmpty { result.append(("更早", older)) }
        return result
    }

    var body: some View {
        VStack(spacing: 0) {
            // Unified 42pt Traffic-Light Titlebar Header (zero dead bar above!)
            ZStack {
                TopBarDoubleClickDragView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 6) {
                    // Exact clearance for macOS traffic lights (x: 14..68)
                    Color.clear.frame(width: 68, height: 1)

                    Button(action: onToggleSidebar) {
                        Image(systemName: "sidebar.left")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(DeskTheme.textSecondary)
                            .frame(width: 26, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("收起侧边栏 (⌘\\)")

                    Spacer(minLength: 4)

                    Button {
                        state.addNewTab()
                    } label: {
                        Image(systemName: "plus.square.on.square")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(DeskTheme.textSecondary)
                            .frame(width: 26, height: 26)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.04)))
                    }
                    .buttonStyle(.plain)
                    .disabled(state.isStreaming)
                    .help("新建标签页 (⌘T)")
                }
                .padding(.horizontal, 10)
            }
            .frame(height: 38)
            .overlay(alignment: .bottom) {
                Rectangle().fill(DeskTheme.hairline).frame(height: 0.8)
            }

            // Primary New Thread + Workspace Switcher + Search
            VStack(spacing: 8) {
                // Single crisp Primary New Thread Button (Antigravity style)
                Button {
                    state.startNewConversation()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 11.8, weight: .medium))
                            .foregroundStyle(DeskTheme.textPrimary)
                        Text("新建对话")
                            .font(.system(size: 12.2, weight: .medium))
                            .foregroundStyle(DeskTheme.textPrimary)
                        Spacer()
                        Text("⌘N")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(DeskTheme.textTertiary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(DeskTheme.elevatedSurface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(DeskTheme.borderSubtle, lineWidth: 0.8)
                            )
                    )
                }
                .buttonStyle(.plain)
                .disabled(!state.isComposerReady)

                workspaceRow

                // Recessed Search Field
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(DeskTheme.textTertiary)
                    TextField("搜索对话…", text: $state.sidebarSearchText)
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
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(DeskTheme.windowBackground)
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(DeskTheme.hairline, lineWidth: 0.75)
                        )
                )
            }
            .padding(.horizontal, 10)
            .padding(.top, 6)
            .padding(.bottom, 10)

            // Conversations Header & Scope Toggle
            HStack(spacing: 6) {
                Text("对话")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DeskTheme.textTertiary)

                if !displayedSessions.isEmpty {
                    Text("\(displayedSessions.count)")
                        .font(.system(size: 9.8, weight: .medium, design: .monospaced))
                        .foregroundStyle(DeskTheme.textTertiary)
                }

                Spacer()

                // Scope toggle: All vs Current Workspace
                Button {
                    filterCurrentWorkspaceOnly.toggle()
                } label: {
                    Text(filterCurrentWorkspaceOnly ? "当前目录" : "全部")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(filterCurrentWorkspaceOnly ? DeskTheme.blue : DeskTheme.textTertiary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(filterCurrentWorkspaceOnly ? DeskTheme.blue.opacity(0.14) : Color.white.opacity(0.04))
                        )
                }
                .buttonStyle(.plain)
                .help("筛选全部历史会话或仅当前工作区会话")

                Button {
                    Task { await state.refreshSessionsList() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(DeskTheme.textTertiary)
                        .rotationEffect(.degrees(state.isLoadingSessions ? 360 : 0))
                        .animation(
                            state.isLoadingSessions ? .linear(duration: 0.8).repeatForever(autoreverses: false) : .default,
                            value: state.isLoadingSessions
                        )
                }
                .buttonStyle(.plain)
                .help("刷新历史会话列表")
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 5)

            // Chronologically Grouped Sessions List
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if groupedSessions.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "bubble.left.and.text.bubble.right")
                                .font(.system(size: 17))
                                .foregroundStyle(DeskTheme.textTertiary.opacity(0.7))
                            Text(state.sidebarSearchText.isEmpty ? "暂无历史对话" : "未找到匹配对话")
                                .font(.system(size: 11.8))
                                .foregroundStyle(DeskTheme.textTertiary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 42)
                    } else {
                        ForEach(groupedSessions, id: \.title) { group in
                            Text(group.title)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(DeskTheme.textTertiary)
                                .padding(.horizontal, 10)
                                .padding(.top, 8)
                                .padding(.bottom, 3)

                            ForEach(group.items) { item in
                                sessionRow(item)
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 12)
            }
            .frame(maxHeight: .infinity)

            Rectangle()
                .fill(DeskTheme.hairline)
                .frame(height: 0.8)

            // Antigravity Docked Utility Footer (Engines + NotchIsland)
            VStack(spacing: 7) {
                HStack(spacing: 6) {
                    engineChip(
                        label: "AGY",
                        available: state.connectionState == .ready,
                        isActive: state.activeProvider == .agy && !state.collabConfig.isEnabled,
                        accent: DeskTheme.blue
                    ) {
                        state.selectProvider(.agy)
                    }

                    engineChip(
                        label: "Codex",
                        available: state.codexStatus.isAvailable,
                        isActive: state.activeProvider == .codex && !state.collabConfig.isEnabled,
                        accent: AIBrand.codex.accentColor
                    ) {
                        state.selectProvider(.codex)
                    }

                    engineChip(
                        label: "Claude",
                        available: state.claudeCodeStatus.isAvailable,
                        isActive: state.activeProvider == .claudeCode && !state.collabConfig.isEnabled,
                        accent: AIBrand.claude.accentColor
                    ) {
                        state.selectProvider(.claudeCode)
                    }
                }

                HStack(spacing: 6) {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 6, height: 6)
                    Text("v\(state.updater.currentVersion)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(DeskTheme.textTertiary)
                    Spacer()
                    SidebarUpdateStatusButton(updater: state.updater)
                    Button {
                        state.cycleAppearanceMode()
                    } label: {
                        Image(systemName: state.appearanceMode.icon)
                            .font(.system(size: 10.5))
                            .foregroundStyle(DeskTheme.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .help("一键切换日夜外观：当前 \(state.appearanceMode.title)")
                    Button {
                        state.toggleNotchIslandSync()
                    } label: {
                        Image(systemName: state.notchSyncEnabled ? "sparkles.rectangle.stack.fill" : "sparkles.rectangle.stack")
                            .font(.system(size: 10.5))
                            .foregroundStyle(state.notchSyncEnabled ? DeskTheme.blue : DeskTheme.textTertiary)
                    }
                    .buttonStyle(.plain)
                    .help(state.notchSyncEnabled ? "NotchIsland 刘海联动已开启（点击关闭）" : "NotchIsland 刘海联动已关闭（点击开启）")
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
        }
        .background(DeskTheme.sidebarBackground)
    }

    private var workspaceRow: some View {
        Button {
            showWorkspacePopover.toggle()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "folder.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(DeskTheme.textSecondary)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(state.currentWorkspaceDisplayName)
                            .font(.system(size: 12.2, weight: .semibold))
                            .foregroundStyle(DeskTheme.textPrimary)
                            .lineLimit(1)
                        if state.gitStatus.isGitRepo && !state.gitStatus.branchName.isEmpty {
                            Text(state.gitStatus.branchName)
                                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(DeskTheme.textTertiary)
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 1)
                                .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.05)))
                                .lineLimit(1)
                        }
                    }
                    Text(abbreviatedPath(state.workingDirectory.path))
                        .font(.system(size: 9.8, design: .monospaced))
                        .foregroundStyle(DeskTheme.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer()

                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(DeskTheme.textTertiary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6.5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(0.035))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(DeskTheme.hairline, lineWidth: 0.7)
                    )
            )
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showWorkspacePopover, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text("工作区目录")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(DeskTheme.textTertiary)
                    .padding(.horizontal, 9)
                    .padding(.top, 4)
                    .padding(.bottom, 3)

                ForEach(state.recentWorkspaces, id: \.path) { dir in
                    let isCurrent = dir.standardizedFileURL == state.workingDirectory.standardizedFileURL
                    PopoverOptionRow(
                        title: dir.path == NSHomeDirectory() ? "~" : dir.lastPathComponent,
                        subtitle: abbreviatedPath(dir.path),
                        isSelected: isCurrent,
                        accentColor: DeskTheme.blue
                    ) {
                        Image(systemName: "folder.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(isCurrent ? DeskTheme.blue : DeskTheme.textTertiary)
                            .frame(width: 15)
                    } action: {
                        showWorkspacePopover = false
                        state.selectWorkingDirectory(dir)
                    }
                }

                Rectangle().fill(DeskTheme.hairline).frame(height: 0.7).padding(.vertical, 4)

                PopoverOptionRow(
                    title: "打开其他目录…",
                    isSelected: false,
                    accentColor: DeskTheme.blue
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
                    title: "在 Finder 中显示",
                    isSelected: false,
                    accentColor: DeskTheme.blue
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
            .padding(7)
            .frame(width: 264)
            .background(DeskTheme.popoverSurface)
        }
    }

    private func sessionRow(_ item: ACPSessionSummary) -> some View {
        let isActive = item.sessionId == state.activeSessionId
        let isHovered = hoveredSessionId == item.sessionId

        return HStack(spacing: 7) {
            if isActive {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(state.currentBrand.accentColor)
                    .frame(width: 2.5, height: 18)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    if isActive && state.isStreaming {
                        ProgressView()
                            .controlSize(.mini)
                            .scaleEffect(0.55)
                    }
                    Text(item.displayTitle)
                        .font(.system(size: 12.2, weight: isActive ? .medium : .regular))
                        .foregroundStyle(isActive ? DeskTheme.textPrimary : DeskTheme.textSecondary)
                        .lineLimit(1)
                }

                HStack(spacing: 5) {
                    Text(item.workspaceName)
                        .font(.system(size: 10))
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
                        .font(.system(size: 10))
                        .foregroundStyle(DeskTheme.textTertiary)
                        .padding(4)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.06)))
                }
                .buttonStyle(.plain)
                .help("删除此历史会话")
            }
        }
        .padding(.horizontal, isActive ? 7 : 9)
        .padding(.vertical, 6.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isActive ? DeskTheme.surfaceSelected : (isHovered ? DeskTheme.surfaceHover : Color.clear))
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
            if !item.cwd.isEmpty {
                Button {
                    let url = URL(fileURLWithPath: item.cwd)
                    if FileManager.default.fileExists(atPath: url.path) {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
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

    private func engineChip(
        label: String,
        available: Bool,
        isActive: Bool,
        accent: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Circle()
                    .fill(available ? accent : DeskTheme.textTertiary.opacity(0.35))
                    .frame(width: 5.5, height: 5.5)
                Text(label)
                    .font(.system(size: 10.2, weight: isActive ? .semibold : .medium))
                    .foregroundStyle(isActive ? DeskTheme.textPrimary : (available ? DeskTheme.textSecondary : DeskTheme.textTertiary.opacity(0.55)))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4.5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isActive ? DeskTheme.surfaceSelected : DeskTheme.subtleFill)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(isActive ? accent.opacity(0.4) : DeskTheme.hairline, lineWidth: 0.65)
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(state.isStreaming)
        .help(available ? "切换到 \(label) 引擎" : "未检测到 \(label) CLI")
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
        if elapsed < 3600 { return "\(elapsed / 60)m" }
        if elapsed < 86_400 { return "\(elapsed / 3600)h" }
        let days = elapsed / 86_400
        if days == 1 { return "昨天" }
        if days < 30 { return "\(days)d" }
        return "\(days / 30)mo"
    }
}

private struct SidebarUpdateStatusButton: View {
    @ObservedObject var updater: AppUpdaterService

    var body: some View {
        switch updater.status {
        case .checking:
            HStack(spacing: 4) {
                ProgressView().controlSize(.mini).scaleEffect(0.55)
                Text("检查中")
                    .font(.system(size: 9.5))
                    .foregroundStyle(DeskTheme.textTertiary)
            }
        case .upToDate:
            Text("已是最新")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(DeskTheme.green)
        case .downloading(let ver, let progress):
            Text("下载 v\(ver) \(Int((progress * 100).rounded()))%")
                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                .foregroundStyle(DeskTheme.blue)
        case .verifying:
            Text("校验签名…")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(DeskTheme.blue)
        case .readyToRestart(let rel):
            Button {
                updater.applyStagedUpdateAndRestart()
            } label: {
                Text("重启更新 v\(rel.version)")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(DeskTheme.accentButtonForeground)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(DeskTheme.green))
            }
            .buttonStyle(.plain)
            .help("已通过 SHA-256 与代码签名校验，点击立即原子替换并重启")
        case .available(let rel):
            Button {
                updater.downloadAndStage(rel, silent: false)
            } label: {
                Text("新版本 v\(rel.version)")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(DeskTheme.blue)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(DeskTheme.blue.opacity(0.15)))
            }
            .buttonStyle(.plain)
            .help("点击下载并校验 AGYSpark v\(rel.version)")
        case .installing:
            Text("正在更新…")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(DeskTheme.amber)
        case .failed:
            Button {
                updater.checkForUpdates(userInitiated: true)
            } label: {
                Text("重试更新")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(DeskTheme.amber)
            }
            .buttonStyle(.plain)
        case .idle:
            Button {
                updater.checkForUpdates(userInitiated: true)
            } label: {
                Image(systemName: "arrow.down.circle")
                    .font(.system(size: 10.5))
                    .foregroundStyle(DeskTheme.textTertiary)
            }
            .buttonStyle(.plain)
            .help("检查 AGYSpark 更新（GitHub Releases）")
        }
    }
}
