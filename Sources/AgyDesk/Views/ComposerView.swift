import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Slash Command & Mention Models

private struct SlashCommandItem: Identifiable, Equatable {
    let id: String
    let command: String
    let title: String
    let subtitle: String
    let icon: String
    let shortcutHint: String
    var isDynamicServerCommand: Bool = false
}

private struct MentionCandidate: Identifiable, Equatable {
    let id: String
    let label: String
    let detail: String
    let insertToken: String
    let fileURL: URL?
    let icon: String
}

/// Antigravity-style floating Composer box with integrated bottom Model / Mode / Effort / Sandbox toolbar,
/// `@file` + `@git-diff` mention autocomplete, and dynamic `/` slash command palette.
struct ComposerView: View {
    var isCenteredHero: Bool = false

    @ObservedObject var state: AppState
    @State private var isDropTargeted = false
    @State private var editorHeight: CGFloat = 46
    @State private var selectedSlashIndex: Int = 0
    @State private var slashPaletteDismissed: Bool = false
    @State private var selectedMentionIndex: Int = 0
    @State private var mentionPaletteDismissed: Bool = false

    @State private var showModelPopover = false
    @State private var showModePopover = false
    @State private var showEffortPopover = false

    private let builtInCommands: [SlashCommandItem] = [
        SlashCommandItem(
            id: "collab",
            command: "/collab",
            title: "多引擎联动",
            subtitle: "开启或关闭 Gemini / Claude / Codex 协同审查闭环",
            icon: "arrow.triangle.2.circlepath",
            shortcutHint: "⇧⌘L"
        ),
        SlashCommandItem(
            id: "swap",
            command: "/swap",
            title: "互换联动角色",
            subtitle: "一键对调主控/审查官与主力开发引擎",
            icon: "arrow.left.arrow.right",
            shortcutHint: "⇧⌘X"
        ),
        SlashCommandItem(
            id: "engine",
            command: "/engine",
            title: "切换主引擎",
            subtitle: "在 Antigravity / Codex CLI / Claude Code 间切换",
            icon: "cpu",
            shortcutHint: "引擎"
        ),
        SlashCommandItem(
            id: "diff",
            command: "/diff",
            title: "右侧代码面板",
            subtitle: "打开 Git Diff、工作区文件与快照回滚侧栏",
            icon: "sidebar.right",
            shortcutHint: "⇧⌘D"
        ),
        SlashCommandItem(
            id: "review",
            command: "/review",
            title: "审查当前 Diff",
            subtitle: "将工作区全部未提交改动直接交给审查引擎 Review",
            icon: "checkmark.shield.fill",
            shortcutHint: "审查"
        ),
        SlashCommandItem(
            id: "tab",
            command: "/tab",
            title: "新建标签页",
            subtitle: "并行开启一个新的多引擎对话标签页",
            icon: "plus.square.on.square",
            shortcutHint: "⌘T"
        ),
        SlashCommandItem(
            id: "new",
            command: "/new",
            title: "新建对话",
            subtitle: "在当前标签页开始一段全新的空白会话",
            icon: "square.and.pencil",
            shortcutHint: "⌘N"
        ),
        SlashCommandItem(
            id: "model",
            command: "/model",
            title: "切换模型",
            subtitle: "在当前引擎可用模型间快速循环切换",
            icon: "sparkles",
            shortcutHint: "切换"
        ),
        SlashCommandItem(
            id: "plan",
            command: "/plan",
            title: "规划模式",
            subtitle: "开启或关闭只读分析规划模式 (Plan)",
            icon: "map",
            shortcutHint: "Mode"
        ),
        SlashCommandItem(
            id: "effort",
            command: "/effort",
            title: "思考深度",
            subtitle: "循环切换轻量 / 均衡 / 深度 / 极限推理",
            icon: "brain.head.profile",
            shortcutHint: "Effort"
        ),
        SlashCommandItem(
            id: "usage",
            command: "/usage",
            title: "额度详情",
            subtitle: "展开官方 5h / 周额度与重置倒计时",
            icon: "gauge.medium",
            shortcutHint: "⇧⌘U"
        ),
        SlashCommandItem(
            id: "sandbox",
            command: "/sandbox",
            title: "沙箱保护",
            subtitle: "开启或关闭终端安全沙箱",
            icon: "checkmark.shield.fill",
            shortcutHint: "安全"
        ),
        SlashCommandItem(
            id: "verify",
            command: "/verify",
            title: "运行编译验证",
            subtitle: "立即执行当前项目的构建/测试验证命令",
            icon: "checkmark.circle",
            shortcutHint: "Verify"
        ),
        SlashCommandItem(
            id: "compact",
            command: "/compact",
            title: "压缩上下文",
            subtitle: "调用官方 agy conversations compact 释放上下文窗口",
            icon: "arrow.down.right.and.arrow.up.left",
            shortcutHint: "压缩"
        ),
        SlashCommandItem(
            id: "theme",
            command: "/theme",
            title: "切换深浅外观",
            subtitle: "在深色 / 浅色 / 跟随系统外观间循环切换",
            icon: "circle.lefthalf.filled",
            shortcutHint: "主题"
        ),
        SlashCommandItem(
            id: "notch",
            command: "/notch",
            title: "NotchIsland 联动",
            subtitle: "开启或关闭与 NotchIsland 的刘海会话同步",
            icon: "sparkles.rectangle.stack.fill",
            shortcutHint: "刘海"
        )
    ]

    private var allSlashCommands: [SlashCommandItem] {
        var list = builtInCommands
        let existing = Set(list.map { $0.command.lowercased() })
        for dyn in state.availableCommands {
            let cmd = dyn.name.hasPrefix("/") ? dyn.name : "/\(dyn.name)"
            guard !existing.contains(cmd.lowercased()) else { continue }
            list.append(SlashCommandItem(
                id: "acp-\(dyn.name)",
                command: cmd,
                title: dyn.name,
                subtitle: dyn.description.isEmpty ? "服务端斜杠命令" : dyn.description,
                icon: "terminal",
                shortcutHint: "ACP",
                isDynamicServerCommand: true
            ))
        }
        return list
    }

    private var slashQuery: String? {
        guard !slashPaletteDismissed else { return nil }
        let raw = state.draftText
        guard raw.hasPrefix("/"), !raw.contains("\n") else { return nil }
        let token = raw.dropFirst()
        if token.contains(" ") { return nil }
        return String(token).lowercased()
    }

    private var filteredCommands: [SlashCommandItem] {
        guard let q = slashQuery else { return [] }
        if q.isEmpty { return Array(allSlashCommands.prefix(10)) }
        return Array(allSlashCommands.filter {
            $0.command.lowercased().contains(q)
                || $0.title.localizedCaseInsensitiveContains(q)
                || $0.subtitle.localizedCaseInsensitiveContains(q)
        }.prefix(10))
    }

    private var isSlashPaletteVisible: Bool {
        state.isComposerReady && !filteredCommands.isEmpty
    }

    // MARK: - `@file` & `@git-diff` Mention Autocomplete

    private var activeMentionRangeAndQuery: (range: Range<String.Index>, query: String)? {
        guard !mentionPaletteDismissed, !isSlashPaletteVisible else { return nil }
        let text = state.draftText
        guard let atIdx = text.lastIndex(of: "@") else { return nil }
        if atIdx > text.startIndex {
            let prev = text[text.index(before: atIdx)]
            if !prev.isWhitespace && !prev.isNewline {
                return nil
            }
        }
        let afterAt = text[text.index(after: atIdx)...]
        if afterAt.contains(where: { $0.isWhitespace || $0.isNewline }) {
            return nil
        }
        return (atIdx..<text.endIndex, String(afterAt))
    }

    private var filteredMentions: [MentionCandidate] {
        guard let (_, q) = activeMentionRangeAndQuery else { return [] }
        let lower = q.lowercased()
        var results: [MentionCandidate] = []

        if lower.isEmpty || "git-diff".contains(lower) || "diff".contains(lower) {
            results.append(MentionCandidate(
                id: "special-git-diff",
                label: "@git-diff",
                detail: "自动注入当前工作区未提交的 Git Diff（\(state.gitStatus.changes.count) 个改动）",
                insertToken: "@git-diff ",
                fileURL: nil,
                icon: "arrow.triangle.branch"
            ))
        }

        let matchedFiles: [WorkspaceFileEntry]
        if lower.isEmpty {
            matchedFiles = Array(state.workspaceFiles.prefix(8))
        } else {
            matchedFiles = Array(state.workspaceFiles.filter {
                $0.fileName.lowercased().contains(lower) || $0.relativePath.lowercased().contains(lower)
            }.prefix(8))
        }

        for entry in matchedFiles {
            results.append(MentionCandidate(
                id: entry.id,
                label: entry.fileName,
                detail: entry.relativePath,
                insertToken: "\(entry.relativePath) ",
                fileURL: URL(fileURLWithPath: entry.fullPath),
                icon: "doc.text"
            ))
        }
        return results
    }

    private var isMentionPaletteVisible: Bool {
        state.isComposerReady && !filteredMentions.isEmpty
    }

    var body: some View {
        VStack(spacing: 8) {
            // Floating Slash or Mention Palette
            if isSlashPaletteVisible {
                slashPaletteView
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            } else if isMentionPaletteVisible {
                mentionPaletteView
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            // Attachment preview chips
            if !state.attachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(state.attachments) { att in
                            ComposerAttachmentChip(attachment: att) {
                                state.removeAttachment(att.id)
                            }
                        }
                    }
                    .padding(.horizontal, 2)
                }
            }

            // Antigravity Floating Prompt Card
            VStack(spacing: 6) {
                NativeIMESafeTextView(
                    text: $state.draftText,
                    dynamicHeight: $editorHeight,
                    focusTrigger: state.focusSlashTrigger,
                    placeholder: (state.isStreaming && state.collabConfig.isEnabled)
                        ? "小团子们正在讨论中，随时输入插一句（下一轮立即生效）…"
                        : (state.collabConfig.isEnabled
                            ? "把任务丢给小团子议事厅…（@ 引用文件，/ 命令）"
                            : "向 AGYSpark 提问，输入 @ 引用文件或 @git-diff，/ 唤起命令…"),
                    isDisabled: !state.isComposerReady,
                    accentColor: NSColor(DeskTheme.blue),
                    onSubmit: {
                        if isSlashPaletteVisible {
                            executeSelectedSlashCommand()
                        } else if isMentionPaletteVisible {
                            applySelectedMention()
                        } else if handleExactSlashIfTyped() {
                            return
                        } else {
                            state.sendCurrentDraft()
                        }
                    },
                    onArrowUp: {
                        if isSlashPaletteVisible {
                            let count = filteredCommands.count
                            selectedSlashIndex = (selectedSlashIndex - 1 + count) % count
                            return true
                        }
                        if isMentionPaletteVisible {
                            let count = filteredMentions.count
                            selectedMentionIndex = (selectedMentionIndex - 1 + count) % count
                            return true
                        }
                        return false
                    },
                    onArrowDown: {
                        if isSlashPaletteVisible {
                            let count = filteredCommands.count
                            selectedSlashIndex = (selectedSlashIndex + 1) % count
                            return true
                        }
                        if isMentionPaletteVisible {
                            let count = filteredMentions.count
                            selectedMentionIndex = (selectedMentionIndex + 1) % count
                            return true
                        }
                        return false
                    },
                    onTab: {
                        if isSlashPaletteVisible {
                            executeSelectedSlashCommand()
                            return true
                        }
                        if isMentionPaletteVisible {
                            applySelectedMention()
                            return true
                        }
                        return false
                    },
                    onEscape: {
                        if isSlashPaletteVisible {
                            slashPaletteDismissed = true
                            return true
                        }
                        if isMentionPaletteVisible {
                            mentionPaletteDismissed = true
                            return true
                        }
                        return false
                    },
                    onPasteImage: { image in
                        state.attachPastedImage(image)
                    }
                )
                .frame(height: min(max(editorHeight, 44), 190))

                // Integrated Antigravity Bottom Control Bar
                HStack(spacing: 5) {
                    // Quick input tools (+, @, /)
                    composerIconButton(systemName: "plus", help: "添加文件或图片附件") {
                        state.pickAttachments()
                    }

                    composerTextButton("@", isActive: isMentionPaletteVisible, help: "引用工作区文件或 @git-diff") {
                        mentionPaletteDismissed = false
                        if state.draftText.isEmpty || state.draftText.hasSuffix(" ") || state.draftText.hasSuffix("\n") {
                            state.draftText += "@"
                        } else {
                            state.draftText += " @"
                        }
                        state.focusSlashTrigger += 1
                    }

                    composerTextButton("/", isActive: isSlashPaletteVisible, help: "快捷命令 (⌘/)") {
                        slashPaletteDismissed = false
                        state.triggerSlashCommandPalette()
                    }

                    Rectangle()
                        .fill(DeskTheme.hairline)
                        .frame(width: 0.8, height: 14)
                        .padding(.horizontal, 2)

                    // Engine & Model Selector (inside composer like Antigravity!)
                    composerModelSelector

                    // Mode & Effort selectors (for AGY single-engine sessions)
                    if state.activeProvider == .agy && !state.collabConfig.isEnabled {
                        composerModeSelector
                        composerEffortSelector
                    }

                    // Sandbox Shield Toggle
                    composerSandboxButton

                    Spacer(minLength: 6)

                    if !state.liveStatusText.isEmpty && state.isStreaming {
                        HStack(spacing: 5) {
                            ProgressView()
                                .controlSize(.mini)
                                .scaleEffect(0.6)
                            Text(state.liveStatusText)
                                .font(.system(size: 10.8))
                                .foregroundStyle(DeskTheme.textTertiary)
                                .lineLimit(1)
                                .frame(maxWidth: 150, alignment: .trailing)
                        }
                    }

                    // High-contrast Antigravity Submit / Interject / Stop Button
                    if state.isStreaming {
                        if state.collabConfig.isEnabled && !state.draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Button {
                                state.sendCurrentDraft()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "bubble.left.and.exclamationmark.bubble.right.fill")
                                        .font(.system(size: 9.5))
                                    Text("插话")
                                        .font(.system(size: 11.2, weight: .semibold))
                                }
                                .foregroundStyle(DeskTheme.accentButtonForeground)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5.5)
                                .background(Capsule().fill(DeskTheme.blue))
                            }
                            .buttonStyle(.plain)
                            .help("立即把补充意见注入下一轮小团子讨论 (Enter)")
                        }

                        Button {
                            state.stopGeneration()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "stop.fill")
                                    .font(.system(size: 9))
                                Text("停止")
                                    .font(.system(size: 11.2, weight: .semibold))
                            }
                            .foregroundStyle(DeskTheme.red)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5.5)
                            .background(
                                Capsule()
                                    .fill(DeskTheme.red.opacity(0.14))
                                    .overlay(Capsule().stroke(DeskTheme.red.opacity(0.35), lineWidth: 0.8))
                            )
                        }
                        .buttonStyle(.plain)
                        .help("停止生成 (⌘.)")
                    } else {
                        let canSend = state.isComposerReady
                            && (!state.draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !state.attachments.isEmpty)
                        Button {
                            if isSlashPaletteVisible {
                                executeSelectedSlashCommand()
                            } else if isMentionPaletteVisible {
                                applySelectedMention()
                            } else if !handleExactSlashIfTyped() {
                                state.sendCurrentDraft()
                            }
                        } label: {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundStyle(canSend ? DeskTheme.invertedText : DeskTheme.textTertiary)
                                .frame(width: 28, height: 28)
                                .background(
                                    Circle()
                                        .fill(canSend ? DeskTheme.textPrimary : DeskTheme.pillFill)
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSend)
                        .help("发送消息 (Enter)")
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 10)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(DeskTheme.elevatedSurface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .stroke(
                                isDropTargeted ? DeskTheme.blue : DeskTheme.borderStrong,
                                lineWidth: isDropTargeted ? 1.4 : 0.85
                            )
                    )
                    .shadow(color: Color.black.opacity(0.32), radius: 14, y: 4)
            )
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                handleDrop(providers: providers)
            }
        }
        .frame(maxWidth: isCenteredHero ? 740 : 780)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.bottom, isCenteredHero ? 4 : 14)
        .padding(.top, 4)
        .onChange(of: state.draftText) { _, newValue in
            selectedSlashIndex = 0
            selectedMentionIndex = 0
            if !newValue.hasPrefix("/") {
                slashPaletteDismissed = false
            }
            if !newValue.contains("@") {
                mentionPaletteDismissed = false
            }
        }
        .animation(.easeOut(duration: 0.14), value: isSlashPaletteVisible)
        .animation(.easeOut(duration: 0.14), value: isMentionPaletteVisible)
    }

    // MARK: - Composer Integrated Controls (Antigravity Style)

    private var composerModelSelector: some View {
        Button {
            showModelPopover.toggle()
        } label: {
            HStack(spacing: 5) {
                BrandLogoView(brand: state.currentBrand, size: 13)
                Text(state.currentModelDisplayName)
                    .font(.system(size: 11.2, weight: .medium))
                    .foregroundStyle(DeskTheme.textSecondary)
                    .lineLimit(1)
                    .frame(maxWidth: 118, alignment: .leading)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(DeskTheme.textTertiary)
            }
            .padding(.horizontal, 7.5)
            .padding(.vertical, 4.5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.white.opacity(0.045))
            )
        }
        .buttonStyle(.plain)
        .disabled(state.isStreaming)
        .help("切换 AI 引擎与模型（Antigravity / Codex / Claude Code）")
        .popover(isPresented: $showModelPopover, arrowEdge: .top) {
            EngineModelPickerPopover(state: state) {
                showModelPopover = false
            }
        }
    }

    @ViewBuilder
    private var composerModeSelector: some View {
        if let modeOpt = state.modeOption {
            Button {
                showModePopover.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: modeIcon(modeOpt.currentValue))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(modeTint(modeOpt.currentValue))
                    Text(localizedModeShort(modeOpt.currentValue))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DeskTheme.textSecondary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 7.5, weight: .semibold))
                        .foregroundStyle(DeskTheme.textTertiary)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4.5)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.04)))
            }
            .buttonStyle(.plain)
            .disabled(state.isStreaming || state.connectionState != .ready)
            .help("切换执行模式 (--mode)")
            .popover(isPresented: $showModePopover, arrowEdge: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("执行模式")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(DeskTheme.textTertiary)
                        .padding(.horizontal, 9)
                        .padding(.top, 4)
                        .padding(.bottom, 2)

                    ForEach(modeOpt.options) { choice in
                        PopoverOptionRow(
                            title: localizedModeShort(choice.value),
                            subtitle: localizedModeDesc(choice.value, fallback: choice.description),
                            isSelected: choice.value == modeOpt.currentValue,
                            accentColor: modeTint(choice.value)
                        ) {
                            Image(systemName: modeIcon(choice.value))
                                .font(.system(size: 11))
                                .foregroundStyle(modeTint(choice.value))
                                .frame(width: 15)
                        } action: {
                            showModePopover = false
                            state.updateConfigOption(configId: modeOpt.id, value: choice.value)
                        }
                    }
                }
                .padding(7)
                .frame(width: 264)
                .background(DeskTheme.popoverSurface)
            }
        }
    }

    @ViewBuilder
    private var composerEffortSelector: some View {
        if let effortOpt = state.thoughtLevelOption {
            Button {
                showEffortPopover.toggle()
            } label: {
                HStack(spacing: 3.5) {
                    Image(systemName: "brain.head.profile")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(DeskTheme.textTertiary)
                    Text(localizedEffortShort(effortOpt.currentValue))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DeskTheme.textSecondary)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4.5)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.04)))
            }
            .buttonStyle(.plain)
            .disabled(state.isStreaming || state.connectionState != .ready)
            .help("思考深度 (--effort)")
            .popover(isPresented: $showEffortPopover, arrowEdge: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("思考深度")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(DeskTheme.textTertiary)
                        .padding(.horizontal, 9)
                        .padding(.top, 4)
                        .padding(.bottom, 2)

                    ForEach(effortOpt.options) { choice in
                        PopoverOptionRow(
                            title: localizedEffortTitle(choice.value, fallback: choice.name),
                            subtitle: localizedEffortSubtitle(choice.value),
                            isSelected: choice.value == effortOpt.currentValue,
                            accentColor: DeskTheme.blue
                        ) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 10.5))
                                .foregroundStyle(DeskTheme.blue)
                                .frame(width: 15)
                        } action: {
                            showEffortPopover = false
                            state.updateConfigOption(configId: effortOpt.id, value: choice.value)
                        }
                    }
                }
                .padding(7)
                .frame(width: 230)
                .background(DeskTheme.popoverSurface)
            }
        }
    }

    private var composerSandboxButton: some View {
        Button {
            state.toggleSandbox(!state.sandboxEnabled)
        } label: {
            Image(systemName: state.sandboxEnabled ? "checkmark.shield.fill" : "shield.slash")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(state.sandboxEnabled ? DeskTheme.green : DeskTheme.amber)
                .frame(width: 25, height: 25)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(state.sandboxEnabled ? DeskTheme.green.opacity(0.10) : DeskTheme.amber.opacity(0.12))
                )
        }
        .buttonStyle(.plain)
        .disabled(state.isStreaming || state.connectionState == .connecting)
        .help(state.sandboxEnabled ? "安全沙箱已开启（AGY --sandbox / Codex workspace-write）" : "安全沙箱已关闭（点击重新开启）")
    }

    private func composerIconButton(systemName: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(DeskTheme.textSecondary)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.04)))
        }
        .buttonStyle(.plain)
        .disabled(!state.isComposerReady)
        .help(help)
    }

    private func composerTextButton(_ symbol: String, isActive: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(symbol)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(isActive ? DeskTheme.blue : DeskTheme.textSecondary)
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isActive ? DeskTheme.blue.opacity(0.16) : Color.white.opacity(0.04))
                )
        }
        .buttonStyle(.plain)
        .disabled(!state.isComposerReady)
        .help(help)
    }

    // MARK: - Palettes (`/` & `@`)

    private var slashPaletteView: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("快捷命令")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(DeskTheme.textTertiary)
                Spacer()
                Text("↑↓ 选择 · Enter / Tab 执行 · Esc 关闭")
                    .font(.system(size: 9.8, design: .monospaced))
                    .foregroundStyle(DeskTheme.textTertiary)
            }
            .padding(.horizontal, 10)
            .padding(.top, 4)
            .padding(.bottom, 3)

            ForEach(Array(filteredCommands.enumerated()), id: \.element.id) { idx, cmd in
                let isSelected = idx == min(selectedSlashIndex, max(0, filteredCommands.count - 1))
                Button {
                    executeSlashCommand(cmd)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: cmd.icon)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(isSelected ? DeskTheme.blue : DeskTheme.textSecondary)
                            .frame(width: 16)

                        Text(cmd.command)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(isSelected ? DeskTheme.textPrimary : DeskTheme.textSecondary)
                            .frame(width: 78, alignment: .leading)

                        Text(cmd.title)
                            .font(.system(size: 11.8, weight: .medium))
                            .foregroundStyle(DeskTheme.textPrimary)

                        Text(cmd.subtitle)
                            .font(.system(size: 10.8))
                            .foregroundStyle(DeskTheme.textTertiary)
                            .lineLimit(1)

                        Spacer()

                        Text(cmd.shortcutHint)
                            .font(.system(size: 9.8, weight: .medium, design: .monospaced))
                            .foregroundStyle(DeskTheme.textTertiary)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.05)))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6.5)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isSelected ? DeskTheme.surfaceSelected : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    if hovering { selectedSlashIndex = idx }
                }
            }
        }
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(DeskTheme.popoverSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(DeskTheme.borderStrong, lineWidth: 0.8)
                )
                .shadow(color: Color.black.opacity(0.42), radius: 16, y: 6)
        )
    }

    private var mentionPaletteView: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("引用文件与上下文 (@)")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(DeskTheme.textTertiary)
                Spacer()
                Text("↑↓ 选择 · Enter / Tab 插入 · Esc 关闭")
                    .font(.system(size: 9.8, design: .monospaced))
                    .foregroundStyle(DeskTheme.textTertiary)
            }
            .padding(.horizontal, 10)
            .padding(.top, 4)
            .padding(.bottom, 3)

            ForEach(Array(filteredMentions.enumerated()), id: \.element.id) { idx, item in
                let isSelected = idx == min(selectedMentionIndex, max(0, filteredMentions.count - 1))
                Button {
                    applyMention(item)
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: item.icon)
                            .font(.system(size: 11.2, weight: .medium))
                            .foregroundStyle(isSelected ? DeskTheme.blue : DeskTheme.textSecondary)
                            .frame(width: 16)

                        Text(item.label)
                            .font(.system(size: 11.8, weight: .semibold, design: .monospaced))
                            .foregroundStyle(DeskTheme.textPrimary)
                            .lineLimit(1)

                        Text(item.detail)
                            .font(.system(size: 10.8))
                            .foregroundStyle(DeskTheme.textTertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isSelected ? DeskTheme.surfaceSelected : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    if hovering { selectedMentionIndex = idx }
                }
            }
        }
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(DeskTheme.popoverSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(DeskTheme.borderStrong, lineWidth: 0.8)
                )
                .shadow(color: Color.black.opacity(0.42), radius: 16, y: 6)
        )
    }

    // MARK: - Command & Mention Execution

    private func applySelectedMention() {
        guard !filteredMentions.isEmpty else { return }
        let idx = min(max(0, selectedMentionIndex), filteredMentions.count - 1)
        applyMention(filteredMentions[idx])
    }

    private func applyMention(_ item: MentionCandidate) {
        if let (range, _) = activeMentionRangeAndQuery {
            state.draftText.replaceSubrange(range, with: item.insertToken)
        }
        if let url = item.fileURL {
            state.addAttachments(urls: [url])
        }
        selectedMentionIndex = 0
        mentionPaletteDismissed = false
    }

    private func executeSelectedSlashCommand() {
        guard !filteredCommands.isEmpty else { return }
        let idx = min(max(0, selectedSlashIndex), filteredCommands.count - 1)
        executeSlashCommand(filteredCommands[idx])
    }

    private func handleExactSlashIfTyped() -> Bool {
        let trimmed = state.draftText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let match = allSlashCommands.first(where: { $0.command.lowercased() == trimmed }) {
            executeSlashCommand(match)
            return true
        }
        return false
    }

    private func executeSlashCommand(_ cmd: SlashCommandItem) {
        state.draftText = ""
        slashPaletteDismissed = false
        selectedSlashIndex = 0

        if cmd.isDynamicServerCommand {
            state.sendPrompt(text: cmd.command)
            return
        }

        switch cmd.id {
        case "collab": state.toggleCollabMode()
        case "swap": state.swapCollabRoles()
        case "engine": state.cycleProvider()
        case "diff":
            withAnimation(.easeInOut(duration: 0.18)) {
                if state.showDiffInspector { state.showDiffInspector = false }
                else { state.openDiffInspector() }
            }
        case "review": state.reviewCurrentGitDiff()
        case "tab": state.addNewTab()
        case "new": state.startNewConversation()
        case "model": state.cycleModel()
        case "plan": state.togglePlanMode()
        case "effort": state.cycleEffort()
        case "usage":
            state.refreshUsageInBackground()
            state.showUsagePopover = true
        case "sandbox": state.toggleSandbox(!state.sandboxEnabled)
        case "verify": state.runManualVerify()
        case "compact": state.compactCurrentConversation()
        case "theme": state.cycleAppearanceMode()
        case "notch": state.toggleNotchIslandSync()
        default: break
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                accepted = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    let url: URL?
                    if let data = item as? Data {
                        url = URL(dataRepresentation: data, relativeTo: nil)
                    } else if let direct = item as? URL {
                        url = direct
                    } else {
                        url = nil
                    }
                    guard let resolved = url else { return }
                    Task { @MainActor in
                        state.addAttachments(urls: [resolved])
                    }
                }
            }
        }
        return accepted
    }

    // MARK: - Localization Helpers

    private func localizedEffortShort(_ value: String) -> String {
        switch value.lowercased() {
        case "low": return "Low"
        case "medium": return "Med"
        case "high": return "High"
        case "xhigh": return "XHigh"
        case "max": return "Max"
        default: return value
        }
    }

    private func localizedEffortTitle(_ value: String, fallback: String) -> String {
        switch value.lowercased() {
        case "low": return "Low · 轻量极速"
        case "medium": return "Medium · 均衡思考"
        case "high": return "High · 深度推理"
        case "xhigh": return "XHigh · 极深推理"
        case "max": return "Max · 极限推理"
        default: return fallback
        }
    }

    private func localizedEffortSubtitle(_ value: String) -> String {
        switch value.lowercased() {
        case "low": return "响应最快，适合简单问答"
        case "medium": return "速度与推理质量平衡"
        case "high": return "推荐用于编码与复杂分析"
        case "xhigh", "max": return "深度多步推演与架构设计"
        default: return ""
        }
    }

    private func localizedModeShort(_ value: String) -> String {
        switch value.lowercased() {
        case "plan": return "Plan"
        case "accept-edits": return "Edits"
        case "auto": return "Auto"
        default: return "Ask"
        }
    }

    private func localizedModeDesc(_ value: String, fallback: String) -> String {
        switch value.lowercased() {
        case "plan": return "仅分析与规划，不直接改动文件"
        case "accept-edits": return "自动批准工作区内文件修改"
        case "auto": return "自动批准安全操作，高危仍询问"
        case "default": return "修改文件与执行命令前逐项询问"
        default: return fallback
        }
    }

    private func modeIcon(_ value: String) -> String {
        switch value.lowercased() {
        case "plan": return "map"
        case "accept-edits": return "pencil.and.outline"
        case "auto": return "bolt.fill"
        default: return "hand.raised"
        }
    }

    private func modeTint(_ value: String) -> Color {
        switch value.lowercased() {
        case "plan": return DeskTheme.blue
        case "accept-edits": return DeskTheme.green
        case "auto": return DeskTheme.indigo
        default: return DeskTheme.amber
        }
    }
}

private struct ComposerAttachmentChip: View {
    let attachment: ChatAttachment
    let onRemove: () -> Void

    @State private var thumbnail: NSImage?

    var body: some View {
        HStack(spacing: 6) {
            if attachment.isImage {
                if let thumbnail {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 22, height: 22)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                } else {
                    Image(systemName: "photo")
                        .font(.system(size: 11))
                        .foregroundStyle(DeskTheme.blue)
                }
            } else {
                Image(systemName: "doc.text")
                    .font(.system(size: 11))
                    .foregroundStyle(DeskTheme.textSecondary)
            }

            Text(attachment.fileName)
                .font(.system(size: 11.2, weight: .medium))
                .foregroundStyle(DeskTheme.textPrimary)
                .lineLimit(1)
                .frame(maxWidth: 160, alignment: .leading)

            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(DeskTheme.textTertiary)
                    .padding(3)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4.5)
        .deskGlassCard(cornerRadius: 7)
        .task(id: attachment.url) {
            if attachment.isImage {
                thumbnail = await RenderCache.shared.loadThumbnailAsync(url: attachment.url, maxPixelSize: 96)
            }
        }
    }
}

// MARK: - Native IME-Safe NSTextView Wrapper

struct NativeIMESafeTextView: NSViewRepresentable {
    @Binding var text: String
    @Binding var dynamicHeight: CGFloat
    let focusTrigger: Int
    let placeholder: String
    let isDisabled: Bool
    let accentColor: NSColor
    let onSubmit: () -> Void
    let onArrowUp: () -> Bool
    let onArrowDown: () -> Bool
    let onTab: () -> Bool
    let onEscape: () -> Bool
    let onPasteImage: (NSImage) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.hasHorizontalScroller = false
        scrollView.borderType = .noBorder

        let tv = AgyComposerNSTextView()
        tv.delegate = context.coordinator
        tv.onSubmit = onSubmit
        tv.onArrowUp = onArrowUp
        tv.onArrowDown = onArrowDown
        tv.onTab = onTab
        tv.onEscape = onEscape
        tv.onPasteImage = onPasteImage
        tv.placeholderString = placeholder
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.drawsBackground = false
        tv.backgroundColor = .clear
        tv.font = NSFont.systemFont(ofSize: 14, weight: .regular)
        tv.textColor = DeskTheme.primaryTextNSColor
        tv.insertionPointColor = accentColor
        tv.selectedTextAttributes = [
            .backgroundColor: accentColor.withAlphaComponent(0.28),
            .foregroundColor: DeskTheme.primaryTextNSColor
        ]
        tv.textContainerInset = NSSize(width: 2, height: 6)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.string = text
        tv.isEditable = !isDisabled

        scrollView.documentView = tv
        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let tv = nsView.documentView as? AgyComposerNSTextView else { return }
        tv.onSubmit = onSubmit
        tv.onArrowUp = onArrowUp
        tv.onArrowDown = onArrowDown
        tv.onTab = onTab
        tv.onEscape = onEscape
        tv.onPasteImage = onPasteImage
        if tv.placeholderString != placeholder {
            tv.placeholderString = placeholder
            if tv.string.isEmpty {
                tv.needsDisplay = true
            }
        }
        tv.insertionPointColor = accentColor
        tv.isEditable = !isDisabled

        if !tv.hasMarkedText(), tv.string != text {
            tv.string = text
            tv.needsDisplay = true
            context.coordinator.recalculateHeight(for: tv)
        }

        if context.coordinator.lastFocusTrigger != focusTrigger {
            context.coordinator.lastFocusTrigger = focusTrigger
            DispatchQueue.main.async {
                tv.window?.makeFirstResponder(tv)
                let end = (tv.string as NSString).length
                tv.setSelectedRange(NSRange(location: end, length: 0))
            }
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NativeIMESafeTextView
        var lastFocusTrigger: Int

        init(_ parent: NativeIMESafeTextView) {
            self.parent = parent
            self.lastFocusTrigger = parent.focusTrigger
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? AgyComposerNSTextView else { return }
            if !tv.hasMarkedText() {
                parent.text = tv.string
            }
            tv.needsDisplay = true
            recalculateHeight(for: tv)
        }

        @MainActor
        func recalculateHeight(for tv: NSTextView) {
            guard let layoutManager = tv.layoutManager,
                  let textContainer = tv.textContainer else { return }
            layoutManager.ensureLayout(for: textContainer)
            let usedRect = layoutManager.usedRect(for: textContainer)
            let target = max(44, min(190, ceil(usedRect.height + tv.textContainerInset.height * 2 + 6)))
            if abs(parent.dynamicHeight - target) > 1 {
                Task { @MainActor in
                    self.parent.dynamicHeight = target
                }
            }
        }
    }
}

final class AgyComposerNSTextView: NSTextView {
    var onSubmit: (() -> Void)?
    var onArrowUp: (() -> Bool)?
    var onArrowDown: (() -> Bool)?
    var onTab: (() -> Bool)?
    var onEscape: (() -> Bool)?
    var onPasteImage: ((NSImage) -> Void)?
    var placeholderString: String = ""

    override func keyDown(with event: NSEvent) {
        if !hasMarkedText() {
            switch event.keyCode {
            case 36, 76:
                if !event.modifierFlags.contains(.shift) {
                    onSubmit?()
                    return
                }
            case 126:
                if onArrowUp?() == true { return }
            case 125:
                if onArrowDown?() == true { return }
            case 48:
                if onTab?() == true { return }
            case 53:
                if onEscape?() == true { return }
            default:
                break
            }
        }
        super.keyDown(with: event)
    }

    override func paste(_ sender: Any?) {
        let pb = NSPasteboard.general
        if pb.string(forType: .string) == nil, let image = NSImage(pasteboard: pb) {
            onPasteImage?(image)
            return
        }
        pasteAsPlainText(sender)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty && !hasMarkedText() && !placeholderString.isEmpty {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font ?? NSFont.systemFont(ofSize: 14),
                .foregroundColor: DeskTheme.placeholderNSColor
            ]
            let inset = textContainerInset
            let pad = textContainer?.lineFragmentPadding ?? 5
            let rect = NSRect(
                x: inset.width + pad,
                y: inset.height,
                width: bounds.width - (inset.width + pad) * 2,
                height: bounds.height - inset.height * 2
            )
            placeholderString.draw(in: rect, withAttributes: attrs)
        }
    }
}
