import SwiftUI

/// Minimal, Antigravity-style top workspace bar:
/// Left: Workspace Breadcrumb / Active Conversation Title + Git branch.
/// Right: Multi-Engine Collab trigger, compact Quota/Context pill, and Side Pane (Changes/Files/Snapshots) toggle.
/// (Model, Mode, Effort, and Sandbox live directly in the Composer footer bar — matching Antigravity's ergonomics!)
struct TopControlBar: View {
    @ObservedObject var state: AppState
    let isSidebarVisible: Bool
    let onToggleSidebar: () -> Void

    var body: some View {
        ZStack {
            DeskTheme.windowBackground
            TopBarDoubleClickDragView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 8) {
                if !isSidebarVisible {
                    // Exact clearance for macOS traffic lights when sidebar is collapsed
                    Color.clear.frame(width: 66, height: 1)

                    Button(action: onToggleSidebar) {
                        Image(systemName: "sidebar.left")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(DeskTheme.textSecondary)
                            .frame(width: 26, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("展开侧边栏 (⌘\\)")
                }

                // Left: Antigravity-style Breadcrumb (Workspace / Thread Title)
                HStack(spacing: 6) {
                    Text(state.currentWorkspaceDisplayName)
                        .font(.system(size: 12.2, weight: .medium))
                        .foregroundStyle(DeskTheme.textSecondary)
                        .lineLimit(1)

                    Text("/")
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(DeskTheme.textTertiary.opacity(0.6))

                    Text(state.activeSessionTitle)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(DeskTheme.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if state.gitStatus.isGitRepo && !state.gitStatus.branchName.isEmpty {
                        HStack(spacing: 3.5) {
                            Image(systemName: "arrow.triangle.branch")
                                .font(.system(size: 9, weight: .semibold))
                            Text(state.gitStatus.branchName)
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .lineLimit(1)
                        }
                        .foregroundStyle(DeskTheme.textTertiary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(DeskTheme.pillFill)
                        )
                    }
                }
                .allowsHitTesting(false)
                .frame(maxWidth: 420, alignment: .leading)
                .layoutPriority(0)

                Spacer(minLength: 8)

                // Right: Restrained Action Controls (never wrap/clip)
                HStack(spacing: 7) {
                    collabModeButton
                    contextAndQuotaButton
                    sidePaneToggleButton
                }
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
            }
            .padding(.horizontal, 14)
        }
        .frame(height: 38)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DeskTheme.hairline).frame(height: 0.8)
        }
    }

    // MARK: - Multi-Agent Collab Pill

    private var collabModeButton: some View {
        let on = state.collabConfig.isEnabled
        let accent = state.collabConfig.director.brand.accentColor

        return Button {
            state.showCollabPopover.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(on ? accent : DeskTheme.textSecondary)

                if on {
                    if state.collabConfig.mode.isTrioMode {
                        BrandLogoView(brand: .gemini, size: 11.5)
                        BrandLogoView(brand: .codex, size: 11.5)
                        BrandLogoView(brand: .claude, size: 11.5)
                        Text(state.collabConfig.mode.shortTitle)
                            .font(.system(size: 11.2, weight: .medium))
                            .foregroundStyle(DeskTheme.textPrimary)
                            .lineLimit(1)
                    } else {
                        BrandLogoView(brand: state.collabConfig.director.brand, size: 12)
                        Text("⇄")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(DeskTheme.textTertiary)
                        BrandLogoView(brand: state.collabConfig.worker.brand, size: 12)
                        Text("\(state.collabConfig.director.shortName) · \(state.collabConfig.worker.shortName)")
                            .font(.system(size: 11.2, weight: .medium))
                            .foregroundStyle(DeskTheme.textPrimary)
                            .lineLimit(1)
                    }
                } else {
                    Text("多引擎联动")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(DeskTheme.textSecondary)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(on ? accent.opacity(0.12) : DeskTheme.pillFill)
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(on ? accent.opacity(0.38) : DeskTheme.hairline, lineWidth: 0.8)
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(state.isStreaming)
        .help("配置 Gemini / Claude / Codex 互相指挥与审查闭环 (⇧⌘L)")
        .popover(isPresented: $state.showCollabPopover, arrowEdge: .bottom) {
            CollabConfigPopoverView(state: state)
        }
    }

    // MARK: - Unified Context Ring & Quota Pill

    @ViewBuilder
    private var contextAndQuotaButton: some View {
        if state.connectionState == .ready || state.contextUsage != nil {
            let activeGroup = state.usageReport?.groups.first(where: {
                state.currentBrand == .gemini ? $0.isGemini : !$0.isGemini
            }) ?? state.usageReport?.groups.first
            let pct = activeGroup?.fiveHourBucket?.remainingPercent
            let color: Color = {
                guard let pct else { return DeskTheme.textSecondary }
                return pct >= 50 ? DeskTheme.green : (pct >= 20 ? DeskTheme.amber : DeskTheme.red)
            }()

            Button {
                state.showUsagePopover.toggle()
                if state.showUsagePopover {
                    state.refreshUsageInBackground()
                }
            } label: {
                HStack(spacing: 6) {
                    if let ctx = state.contextUsage, ctx.size > 0 {
                        Circle()
                            .trim(from: 0, to: max(0.08, ctx.ratio))
                            .stroke(
                                ctx.ratio > 0.78 ? DeskTheme.amber : DeskTheme.blue,
                                style: StrokeStyle(lineWidth: 1.8, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                            .frame(width: 11, height: 11)
                            .background(Circle().stroke(DeskTheme.trackFill, lineWidth: 1.8))
                        Text(DeskTheme.formatTokenCount(ctx.used))
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(DeskTheme.textSecondary)
                    } else {
                        Circle()
                            .fill(color)
                            .frame(width: 6, height: 6)
                    }

                    if let pct {
                        Text("\(pct)%")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(DeskTheme.textSecondary)
                    } else if state.contextUsage == nil {
                        Text("额度")
                            .font(.system(size: 10.8, weight: .medium))
                            .foregroundStyle(DeskTheme.textSecondary)
                    }
                }
                .padding(.horizontal, 8.5)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.white.opacity(0.04))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(DeskTheme.hairline, lineWidth: 0.75)
                        )
                )
            }
            .buttonStyle(.plain)
            .help("查看上下文占用与官方 5h / 周额度详情 (⇧⌘U)")
            .popover(isPresented: $state.showUsagePopover, arrowEdge: .bottom) {
                QuotaDetailPopoverView(state: state)
            }
        }
    }

    // MARK: - Antigravity Right Side Pane Toggle (`Changes` / `Files` / `Snapshots`)

    private var sidePaneToggleButton: some View {
        let dirtyCount = state.gitStatus.changes.count
        let isOpen = state.showDiffInspector

        return Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                if isOpen {
                    state.showDiffInspector = false
                } else {
                    state.openDiffInspector()
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "sidebar.right")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isOpen ? DeskTheme.textPrimary : DeskTheme.textSecondary)

                if dirtyCount > 0 {
                    Text("\(dirtyCount)")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(DeskTheme.amber)
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(DeskTheme.amber.opacity(0.16)))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isOpen ? DeskTheme.surfaceSelected : Color.white.opacity(0.04))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(isOpen ? DeskTheme.borderStrong : DeskTheme.hairline, lineWidth: 0.75)
                    )
            )
        }
        .buttonStyle(.plain)
        .help("展开/收起右侧边栏：代码改动 Diff、工作区文件与快照回滚 (⇧⌘D)")
    }
}

// MARK: - Reusable Engine & Model Popover (Hosted by Composer Footer)

struct EngineModelPickerPopover: View {
    @ObservedObject var state: AppState
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Provider Segmented Row
            HStack(spacing: 4) {
                ForEach(AgentProvider.allCases) { prov in
                    let isSelected = state.activeProvider == prov
                    let available = state.isProviderAvailable(prov)
                    Button {
                        state.selectProvider(prov)
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(available ? DeskTheme.green : DeskTheme.textTertiary.opacity(0.45))
                                .frame(width: 5.5, height: 5.5)
                            Text(prov.shortName)
                                .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                        }
                        .foregroundStyle(isSelected ? DeskTheme.textPrimary : DeskTheme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5.5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelected ? DeskTheme.surfaceSelected : Color.white.opacity(0.03))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(isSelected ? prov.defaultBrand.accentColor.opacity(0.45) : Color.clear, lineWidth: 0.7)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Rectangle().fill(DeskTheme.hairline).frame(height: 0.7)

            switch state.activeProvider {
            case .agy:
                if let modelOpt = state.modelOption {
                    Text("Antigravity 模型")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(DeskTheme.textTertiary)
                        .padding(.horizontal, 6)

                    ForEach(modelOpt.options) { choice in
                        let choiceBrand = AIBrand.resolve(modelName: choice.value)
                        PopoverOptionRow(
                            title: choice.name,
                            isSelected: choice.value == modelOpt.currentValue,
                            accentColor: choiceBrand.accentColor
                        ) {
                            BrandLogoView(brand: choiceBrand, size: 15)
                        } action: {
                            onDismiss()
                            state.updateConfigOption(configId: modelOpt.id, value: choice.value)
                        }
                    }
                } else {
                    Text("Antigravity 引擎尚未就绪，可先切换到 Codex CLI 使用")
                        .font(.system(size: 11.5))
                        .foregroundStyle(DeskTheme.textSecondary)
                        .padding(6)
                }

            case .codex:
                HStack {
                    Text("OpenAI Codex CLI")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(DeskTheme.textTertiary)
                    Spacer()
                    Text(state.codexStatus.isAvailable ? state.codexStatus.version : "未安装")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(state.codexStatus.isAvailable ? DeskTheme.green : DeskTheme.red)
                }
                .padding(.horizontal, 6)

                if state.codexStatus.isAvailable {
                    ForEach(AppState.codexModelChoices, id: \.value) { item in
                        PopoverOptionRow(
                            title: item.name,
                            subtitle: item.desc,
                            isSelected: state.selectedCodexModel == item.value,
                            accentColor: AIBrand.codex.accentColor
                        ) {
                            BrandLogoView(brand: .codex, size: 15)
                        } action: {
                            state.selectedCodexModel = item.value
                            onDismiss()
                        }
                    }
                } else {
                    Text("未检测到 `codex` CLI。安装命令：npm i -g @openai/codex")
                        .font(.system(size: 11))
                        .foregroundStyle(DeskTheme.textSecondary)
                        .padding(6)
                }

            case .claudeCode:
                HStack {
                    Text("Anthropic Claude Code CLI")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(DeskTheme.textTertiary)
                    Spacer()
                    Text(state.claudeCodeStatus.isAvailable ? state.claudeCodeStatus.version : "未安装")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(state.claudeCodeStatus.isAvailable ? DeskTheme.green : DeskTheme.amber)
                }
                .padding(.horizontal, 6)

                if state.claudeCodeStatus.isAvailable {
                    ForEach(AppState.claudeCodeModelChoices, id: \.value) { item in
                        PopoverOptionRow(
                            title: item.name,
                            subtitle: item.desc,
                            isSelected: state.selectedClaudeCodeModel == item.value,
                            accentColor: AIBrand.claude.accentColor
                        ) {
                            BrandLogoView(brand: .claude, size: 15)
                        } action: {
                            state.selectedClaudeCodeModel = item.value
                            onDismiss()
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("未检测到独立 `claude` CLI（可直接使用 AGY 里的 Claude 模型，或安装）：")
                            .font(.system(size: 11))
                            .foregroundStyle(DeskTheme.textSecondary)
                        Text("npm install -g @anthropic-ai/claude-code")
                            .font(.system(size: 10.2, design: .monospaced))
                            .foregroundStyle(AIBrand.claude.accentColor)
                            .textSelection(.enabled)
                    }
                    .padding(6)
                }
            }

            Rectangle().fill(DeskTheme.hairline).frame(height: 0.7)

            HStack {
                Button {
                    Task { await state.refreshExternalCLIs() }
                } label: {
                    Label("重新检测 CLI", systemImage: "arrow.clockwise")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(DeskTheme.textSecondary)
                }
                .buttonStyle(.plain)
                Spacer()
                Button {
                    onDismiss()
                    state.showCollabPopover = true
                } label: {
                    Label("多引擎联动配置 →", systemImage: "arrow.triangle.2.circlepath")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(DeskTheme.blue)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)
        }
        .padding(10)
        .frame(width: 288)
        .background(DeskTheme.popoverSurface)
    }
}

// MARK: - Multi-Agent Collaboration Config Popover

struct CollabConfigPopoverView: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 7) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DeskTheme.blue)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("多引擎协同编排")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(DeskTheme.textPrimary)
                        Text("Gemini · Claude · Codex 互相指挥与代码审查")
                            .font(.system(size: 10.2))
                            .foregroundStyle(DeskTheme.textTertiary)
                    }
                }
                Spacer()
                Toggle("", isOn: $state.collabConfig.isEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
            }

            Rectangle().fill(DeskTheme.hairline).frame(height: 0.7)

            // Workflow Modes
            VStack(alignment: .leading, spacing: 5) {
                Text("协同工作流")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(DeskTheme.textTertiary)

                ForEach(CollabWorkflowMode.allCases) { mode in
                    let isSelected = state.collabConfig.mode == mode
                    Button {
                        state.collabConfig.mode = mode
                        if !state.collabConfig.isEnabled {
                            state.collabConfig.isEnabled = true
                        }
                    } label: {
                        HStack(alignment: .top, spacing: 9) {
                            Image(systemName: mode.icon)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(isSelected ? DeskTheme.blue : DeskTheme.textSecondary)
                                .frame(width: 16, height: 18)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(mode.title)
                                    .font(.system(size: 11.8, weight: .medium))
                                    .foregroundStyle(DeskTheme.textPrimary)
                                Text(mode.subtitle)
                                    .font(.system(size: 10))
                                    .foregroundStyle(DeskTheme.textTertiary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 4)
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(DeskTheme.blue)
                            }
                        }
                        .padding(8)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isSelected ? DeskTheme.surfaceSelected : Color.white.opacity(0.025))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(isSelected ? DeskTheme.blue.opacity(0.4) : DeskTheme.hairline, lineWidth: 0.75)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            if !state.collabConfig.mode.isTrioMode {
                // Role Pairing + One-Click Swap (for 2-agent workflows)
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text("角色分工")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(DeskTheme.textTertiary)
                        Spacer()
                        Button {
                            state.swapCollabRoles()
                        } label: {
                            Label("一键互换", systemImage: "arrow.left.arrow.right")
                                .font(.system(size: 10.2, weight: .medium))
                                .foregroundStyle(DeskTheme.blue)
                                .padding(.horizontal, 7.5)
                                .padding(.vertical, 3)
                                .background(RoundedRectangle(cornerRadius: 6).fill(DeskTheme.blue.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                    }

                    rolePickerRow(
                        title: state.collabConfig.mode == .dualDebate ? "专家 A（最终裁决）" : "主控 / 审查官",
                        selection: $state.collabConfig.director
                    )
                    rolePickerRow(
                        title: state.collabConfig.mode == .dualDebate ? "专家 B（第二意见）" : "主力开发 / 执行方",
                        selection: $state.collabConfig.worker
                    )
                }
            }

            if state.collabConfig.mode != .dualDebate && state.collabConfig.mode != .trioRoundtable {
                VStack(spacing: 7) {
                    HStack {
                        Text("最大审查轮次")
                            .font(.system(size: 11.2))
                            .foregroundStyle(DeskTheme.textSecondary)
                        Spacer()
                        HStack(spacing: 4) {
                            ForEach(1...4, id: \.self) { n in
                                let sel = state.collabConfig.maxReviewRounds == n
                                Button("\(n)轮") {
                                    state.collabConfig.maxReviewRounds = n
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 10.2, weight: sel ? .semibold : .regular, design: .monospaced))
                                .foregroundStyle(sel ? DeskTheme.invertedText : DeskTheme.textSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(RoundedRectangle(cornerRadius: 6).fill(sel ? DeskTheme.textPrimary : DeskTheme.pillFill))
                            }
                        }
                    }

                    HStack {
                        Text("审查未通过时自动打回返工")
                            .font(.system(size: 11.2))
                            .foregroundStyle(DeskTheme.textSecondary)
                        Spacer()
                        Toggle("", isOn: $state.collabConfig.autoFixOnReject)
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .labelsHidden()
                    }

                    HStack {
                        Text("改完自动运行编译/测试验证并自愈")
                            .font(.system(size: 11.2))
                            .foregroundStyle(DeskTheme.textSecondary)
                        Spacer()
                        Toggle("", isOn: $state.collabConfig.autoVerifyBuild)
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .labelsHidden()
                    }
                }
                .padding(9)
                .deskGlassCard(cornerRadius: 8)
            }

            // Review Style Selector
            VStack(alignment: .leading, spacing: 5) {
                Text("审查官性格风格")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(DeskTheme.textTertiary)
                HStack(spacing: 5) {
                    ForEach(ReviewStylePreset.allCases) { style in
                        let sel = state.collabConfig.reviewStyle == style
                        Button(style.title) {
                            state.collabConfig.reviewStyle = style
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.2, weight: sel ? .semibold : .regular))
                        .foregroundStyle(sel ? DeskTheme.accentButtonForeground : DeskTheme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4.5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(sel ? DeskTheme.blue : DeskTheme.pillFill))
                    }
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("快速预设")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(DeskTheme.textTertiary)
                HStack(spacing: 6) {
                    Button {
                        state.collabConfig.mode = .trioPipeline
                        state.collabConfig.isEnabled = true
                    } label: {
                        Text("铁三角全员")
                            .font(.system(size: 10.2, weight: .medium))
                            .foregroundStyle(DeskTheme.textPrimary)
                            .padding(.vertical, 4.5)
                            .frame(maxWidth: .infinity)
                            .background(RoundedRectangle(cornerRadius: 6).fill(DeskTheme.blue.opacity(0.16)))
                    }
                    .buttonStyle(.plain)

                    presetChip(title: "Gemini 审 Codex", dir: .agyGemini, work: .codex)
                    presetChip(title: "Codex 审 Gemini", dir: .codex, work: .agyGemini)
                }
            }
        }
        .padding(14)
        .frame(width: 374)
        .background(DeskTheme.popoverSurface)
    }

    private func rolePickerRow(title: String, selection: Binding<CollabAgentChoice>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(DeskTheme.textSecondary)

            HStack(spacing: 4) {
                ForEach(CollabAgentChoice.allCases) { choice in
                    let isSelected = selection.wrappedValue == choice
                    let avail = state.isAgentChoiceAvailable(choice)
                    Button {
                        selection.wrappedValue = choice
                    } label: {
                        HStack(spacing: 4) {
                            BrandLogoView(brand: choice.brand, size: 12)
                            Text(choice.shortName)
                                .font(.system(size: 10.5, weight: isSelected ? .semibold : .regular))
                                .lineLimit(1)
                        }
                        .foregroundStyle(
                            isSelected
                                ? DeskTheme.textPrimary
                                : (avail ? DeskTheme.textSecondary : DeskTheme.textTertiary.opacity(0.45))
                        )
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5.5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelected ? DeskTheme.surfaceSelected : Color.white.opacity(0.03))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(isSelected ? choice.brand.accentColor.opacity(0.48) : Color.clear, lineWidth: 0.8)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(!avail)
                    .help(state.unavailableReason(for: choice) ?? choice.displayName)
                }
            }
        }
    }

    private func presetChip(title: String, dir: CollabAgentChoice, work: CollabAgentChoice) -> some View {
        let enabled = state.isAgentChoiceAvailable(dir) && state.isAgentChoiceAvailable(work)
        return Button {
            state.collabConfig.director = dir
            state.collabConfig.worker = work
            state.collabConfig.isEnabled = true
        } label: {
            Text(title)
                .font(.system(size: 10.2, weight: .medium))
                .foregroundStyle(enabled ? DeskTheme.textPrimary : DeskTheme.textTertiary)
                .padding(.horizontal, 7)
                .padding(.vertical, 4.5)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.white.opacity(enabled ? 0.05 : 0.02))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(DeskTheme.hairline, lineWidth: 0.65))
                )
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

// MARK: - Quota Detail Popover

struct QuotaDetailPopoverView: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Image(systemName: "gauge.with.dots.needle.67percent")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DeskTheme.blue)
                VStack(alignment: .leading, spacing: 1.5) {
                    Text("额度与上下文")
                        .font(.system(size: 12.8, weight: .semibold))
                        .foregroundStyle(DeskTheme.textPrimary)
                    if let fetched = state.usageReport?.fetchedAt {
                        Text("更新于 \(formattedClock(fetched)) · 0 Token 消耗")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(DeskTheme.textTertiary)
                    } else {
                        Text("通过 agy usage --json 实时读取")
                            .font(.system(size: 10))
                            .foregroundStyle(DeskTheme.textTertiary)
                    }
                }
                Spacer()
                Button {
                    state.refreshUsageInBackground()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(DeskTheme.textSecondary)
                        .rotationEffect(.degrees(state.isRefreshingUsage ? 360 : 0))
                        .animation(
                            state.isRefreshingUsage ? .linear(duration: 0.75).repeatForever(autoreverses: false) : .default,
                            value: state.isRefreshingUsage
                        )
                        .padding(6)
                        .background(Circle().fill(Color.white.opacity(0.06)))
                }
                .buttonStyle(.plain)
                .help("立即刷新额度")
            }

            Rectangle().fill(DeskTheme.hairline).frame(height: 0.7)

            if let report = state.usageReport, !report.groups.isEmpty {
                VStack(spacing: 9) {
                    ForEach(report.groups) { group in
                        quotaGroupCard(group)
                    }
                }
            } else if state.isRefreshingUsage {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在拉取官方额度数据…")
                        .font(.system(size: 11.8))
                        .foregroundStyle(DeskTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 16)
            } else {
                VStack(spacing: 8) {
                    Text("暂未获取到额度数据")
                        .font(.system(size: 11.8))
                        .foregroundStyle(DeskTheme.textSecondary)
                    Button("重新拉取") {
                        state.refreshUsageInBackground()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }

            if let ctx = state.contextUsage, ctx.size > 0 {
                Rectangle().fill(DeskTheme.hairline).frame(height: 0.7)

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("当前会话上下文")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(DeskTheme.textSecondary)
                        Spacer()
                        Text("\(DeskTheme.formatTokenCount(ctx.used)) / \(DeskTheme.formatTokenCount(ctx.size)) (\(Int((ctx.ratio * 100).rounded()))%)")
                            .font(.system(size: 10.2, weight: .medium, design: .monospaced))
                            .foregroundStyle(DeskTheme.textTertiary)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(DeskTheme.trackFill)
                            Capsule()
                                .fill(ctx.ratio > 0.78 ? DeskTheme.amber : DeskTheme.blue)
                                .frame(width: max(4, geo.size.width * ctx.ratio))
                        }
                    }
                    .frame(height: 4.5)
                }
            }
        }
        .padding(13)
        .frame(width: 312)
        .background(DeskTheme.popoverSurface)
    }

    private func quotaGroupCard(_ group: AgyQuotaGroup) -> some View {
        let brand: AIBrand = group.isGemini ? .gemini : .claude
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                BrandLogoView(brand: brand, size: 14)
                Text(group.name)
                    .font(.system(size: 11.8, weight: .semibold))
                    .foregroundStyle(DeskTheme.textPrimary)
                Spacer()
                if let tier = state.tierName, !tier.isEmpty {
                    Text(tier)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(DeskTheme.textSecondary)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(RoundedRectangle(cornerRadius: 4).fill(DeskTheme.pillFill))
                }
            }

            ForEach(group.buckets) { bucket in
                let pct = bucket.remainingPercent
                let barColor: Color = pct >= 50 ? DeskTheme.green : (pct >= 20 ? DeskTheme.amber : DeskTheme.red)
                VStack(alignment: .leading, spacing: 3.5) {
                    HStack {
                        Text(localizedWindowName(bucket.window, fallback: bucket.name))
                            .font(.system(size: 10.8))
                            .foregroundStyle(DeskTheme.textSecondary)
                        Spacer()
                        Text("剩余 \(pct)%")
                            .font(.system(size: 10.8, weight: .semibold, design: .monospaced))
                            .foregroundStyle(barColor)
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(DeskTheme.trackFill)
                            Capsule()
                                .fill(barColor)
                                .frame(width: max(4, geo.size.width * min(max(bucket.remainingFraction, 0), 1)))
                        }
                    }
                    .frame(height: 4.5)

                    if let reset = bucket.resetDate {
                        Text("重置：\(resetCountdownText(reset))（\(formattedClock(reset))）")
                            .font(.system(size: 9.8, design: .monospaced))
                            .foregroundStyle(DeskTheme.textTertiary)
                    }
                }
            }
        }
        .padding(9)
        .deskGlassCard(cornerRadius: 8)
    }

    private func localizedWindowName(_ window: String, fallback: String) -> String {
        switch window.lowercased() {
        case "5h": return "5 小时滑动窗口"
        case "weekly", "7d", "1w": return "每周总额度"
        case "daily", "24h", "1d": return "每日额度"
        default: return fallback
        }
    }

    private static let todayClockFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        return fmt
    }()

    private static let dateClockFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "MM/dd HH:mm"
        return fmt
    }()

    private func formattedClock(_ date: Date) -> String {
        let fmt = Calendar.current.isDateInToday(date) ? Self.todayClockFormatter : Self.dateClockFormatter
        return fmt.string(from: date)
    }

    private func resetCountdownText(_ date: Date) -> String {
        let secs = Int(date.timeIntervalSinceNow)
        if secs <= 0 { return "即将重置" }
        let days = secs / 86_400
        let hours = (secs % 86_400) / 3600
        let mins = (secs % 3600) / 60
        if days > 0 { return "\(days)天\(hours)小时后" }
        if hours > 0 { return "\(hours)小时\(mins)分钟后" }
        return "\(max(1, mins))分钟后"
    }
}
