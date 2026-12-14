import AppKit
import SwiftUI

struct ChatTimelineView: View {
    @ObservedObject var state: AppState

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if state.messages.isEmpty && !state.isSwitchingSession {
                    WelcomeEmptyView(state: state)
                        .frame(maxWidth: 720)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 56)
                        .padding(.horizontal, 24)
                        .padding(.bottom, 24)
                } else {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        ForEach(state.messages) { msg in
                            MessageRowView(
                                message: msg,
                                brand: state.currentBrand,
                                canCrossReview: !state.isStreaming,
                                onCrossReview: { state.crossReviewMessage(msg) },
                                onOpenDiff: { path in state.openDiffInspector(filePath: path) }
                            )
                            .id(msg.id)
                        }

                        if let perm = state.pendingPermission {
                            PermissionApprovalCard(
                                request: perm,
                                onRespond: { option in
                                    state.respondToPermission(option: option)
                                }
                            )
                            .id("permission-card")
                        }

                        Color.clear
                            .frame(height: 16)
                            .id("timeline-bottom")
                    }
                    .frame(maxWidth: 780)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 22)
                }
            }
            .onChange(of: state.messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.16)) {
                    proxy.scrollTo("timeline-bottom", anchor: .bottom)
                }
            }
            .onChange(of: state.messages.last?.text.count) { _, _ in
                if state.isStreaming {
                    proxy.scrollTo("timeline-bottom", anchor: .bottom)
                }
            }
            .onChange(of: state.pendingPermission?.requestID) { _, newValue in
                if newValue != nil {
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo("permission-card", anchor: .bottom)
                    }
                }
            }
        }
    }
}

// MARK: - Antigravity 2.0 Centered Welcome Hero Header & Starter Grid

struct WelcomeHeroHeaderView: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(spacing: 12) {
            AntigravityEmblemView(brand: state.currentBrand, size: 46)

            Text("今天准备推进什么任务？")
                .font(.system(size: 24, weight: .semibold))
                .tracking(-0.45)
                .foregroundStyle(DeskTheme.textPrimary)

            Button {
                state.pickWorkingDirectory()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "folder")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(DeskTheme.textSecondary)
                    Text(state.workingDirectory.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .font(.system(size: 11.2, design: .monospaced))
                        .foregroundStyle(DeskTheme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if state.gitStatus.isGitRepo && !state.gitStatus.branchName.isEmpty {
                        Text("·")
                            .foregroundStyle(DeskTheme.textTertiary)
                        Text(state.gitStatus.branchName)
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(DeskTheme.blue)
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(DeskTheme.elevatedSurface)
                        .overlay(Capsule().stroke(DeskTheme.hairline, lineWidth: 0.8))
                )
            }
            .buttonStyle(.plain)
            .help("点击切换工作区目录 (⇧⌘O)")
        }
        .padding(.horizontal, 24)
    }
}

struct WelcomeStarterGridView: View {
    @ObservedObject var state: AppState

    private struct StarterItem: Identifiable {
        let id = UUID()
        let icon: String
        let title: String
        let subtitle: String
        let prompt: String
        let enableCollab: Bool
    }

    private let starters: [StarterItem] = [
        StarterItem(
            icon: "folder.badge.questionmark",
            title: "梳理项目架构",
            subtitle: "快速分析目录结构、核心入口与构建流程",
            prompt: "帮我快速梳理当前工作区的目录结构、核心模块职责与编译打包方式。",
            enableCollab: false
        ),
        StarterItem(
            icon: "arrow.triangle.2.circlepath",
            title: "多引擎协同开发",
            subtitle: "开启主控规划 → 编码执行 → 自动 Diff 审查闭环",
            prompt: "帮我重构或新增一个功能，先给出架构设计方案，再落地代码并严格审查。",
            enableCollab: true
        ),
        StarterItem(
            icon: "checkmark.shield",
            title: "深度代码体检",
            subtitle: "扫描并发风险、性能瓶颈与潜在边界 Bug",
            prompt: "扫描当前项目最近改动的核心代码，指出潜在的内存、并发或边界风险并给出修复建议。",
            enableCollab: false
        ),
        StarterItem(
            icon: "arrow.triangle.branch",
            title: "审查当前 Git Diff",
            subtitle: "直接注入 @git-diff 进行逐行 Code Review",
            prompt: "请基于 @git-diff 对当前工作区所有未提交改动进行严格的 Code Review。",
            enableCollab: false
        )
    ]

    var body: some View {
        VStack(spacing: 14) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(starters) { item in
                    StarterCardButton(
                        icon: item.icon,
                        title: item.title,
                        subtitle: item.subtitle,
                        accent: item.enableCollab ? DeskTheme.blue : DeskTheme.textSecondary
                    ) {
                        if item.enableCollab && !state.collabConfig.isEnabled {
                            state.toggleCollabMode()
                        }
                        state.draftText = item.prompt
                        state.focusSlashTrigger += 1
                    }
                }
            }

            if state.codexStatus.isAvailable || state.claudeCodeStatus.isAvailable {
                Button {
                    state.showCollabPopover = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(DeskTheme.blue)
                        Text("多引擎协同已就绪：可自由组合 Gemini · Claude · Codex 互相派活与自动审查")
                            .font(.system(size: 11))
                            .foregroundStyle(DeskTheme.textSecondary)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(DeskTheme.textTertiary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(DeskTheme.cardFill)
                            .overlay(Capsule().stroke(DeskTheme.hairline, lineWidth: 0.8))
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: 740)
        .padding(.horizontal, 24)
    }
}

private struct WelcomeEmptyView: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(spacing: 22) {
            WelcomeHeroHeaderView(state: state)
            WelcomeStarterGridView(state: state)
        }
    }
}

private struct StarterCardButton: View {
    let icon: String
    let title: String
    let subtitle: String
    let accent: Color
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    Image(systemName: icon)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(isHovered ? DeskTheme.blue : accent)
                    Text(title)
                        .font(.system(size: 12.8, weight: .medium))
                        .foregroundStyle(DeskTheme.textPrimary)
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(isHovered ? DeskTheme.textSecondary : DeskTheme.textTertiary.opacity(0.4))
                }
                Text(subtitle)
                    .font(.system(size: 11.2))
                    .foregroundStyle(DeskTheme.textTertiary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isHovered ? DeskTheme.surfaceHover : DeskTheme.cardFill)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(isHovered ? DeskTheme.borderStrong : DeskTheme.hairline, lineWidth: 0.8)
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

// MARK: - Single Message Row (Antigravity Editorial Layout)

private struct MessageRowView: View {
    let message: ChatMessage
    let brand: AIBrand
    let canCrossReview: Bool
    let onCrossReview: () -> Void
    let onOpenDiff: (String?) -> Void

    @State private var isThinkingExpanded = false
    @State private var didCopyText = false
    @State private var isHoveringUserPrompt = false
    @State private var didCopyUserPrompt = false

    var body: some View {
        switch message.role {
        case .user:
            userRow
        case .assistant:
            assistantRow
        case .error:
            errorRow
        case .handoff:
            handoffRow
        case .system:
            Text(message.text)
                .font(.system(size: 11.8))
                .foregroundStyle(DeskTheme.textTertiary)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    // Antigravity-style clean full-column prompt card (calm, readable for multi-line engineering prompts)
    private var userRow: some View {
        VStack(alignment: .leading, spacing: 7) {
            if !message.attachments.isEmpty {
                WrapFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(message.attachments) { att in
                        AttachmentPillBadge(attachment: att)
                    }
                }
            }
            if !message.text.isEmpty {
                ZStack(alignment: .topTrailing) {
                    Text(message.text)
                        .font(.system(size: 14, weight: .regular))
                        .lineSpacing(4.5)
                        .foregroundStyle(DeskTheme.textPrimary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 15)
                        .padding(.vertical, 11.5)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(DeskTheme.userPromptSurface)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(DeskTheme.borderSubtle, lineWidth: 0.8)
                                )
                        )

                    if isHoveringUserPrompt || didCopyUserPrompt {
                        Button {
                            let pb = NSPasteboard.general
                            pb.clearContents()
                            pb.setString(message.text, forType: .string)
                            didCopyUserPrompt = true
                            Task {
                                try? await Task.sleep(for: .seconds(1.2))
                                didCopyUserPrompt = false
                            }
                        } label: {
                            Image(systemName: didCopyUserPrompt ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(didCopyUserPrompt ? DeskTheme.green : DeskTheme.textSecondary)
                                .padding(5)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(DeskTheme.popoverSurface)
                                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(DeskTheme.hairline, lineWidth: 0.7))
                                )
                        }
                        .buttonStyle(.plain)
                        .padding(7)
                        .help("复制提问内容")
                    }
                }
                .onHover { isHoveringUserPrompt = $0 }
            }
        }
    }

    private var assistantRow: some View {
        let msgBrand = message.brandOverride ?? (message.modelName.isEmpty ? brand : AIBrand.resolve(modelName: message.modelName))

        return VStack(alignment: .leading, spacing: 11) {
            // Minimalist Agent Header
            HStack(spacing: 7) {
                BrandLogoView(brand: msgBrand, size: 14)
                Text(message.modelName.isEmpty ? msgBrand.displayName : message.modelName)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DeskTheme.textSecondary)

                if let roleBadge = message.agentRoleBadge, !roleBadge.isEmpty {
                    Text(roleBadge)
                        .font(.system(size: 10.2, weight: .medium))
                        .foregroundStyle(msgBrand.accentColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(msgBrand.accentColor.opacity(0.12))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .stroke(msgBrand.accentColor.opacity(0.28), lineWidth: 0.6)
                                )
                        )
                }

                if message.isStreaming {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.68)
                }

                Spacer()
            }

            // 1. Antigravity Whisper-Quiet Thinking Disclosure
            if !message.thinking.isEmpty {
                ThinkingDisclosureView(
                    thinking: message.thinking,
                    isActive: message.isThinkingActive,
                    duration: message.thinkingDuration,
                    isExpanded: $isThinkingExpanded
                )
            }

            // 2. Antigravity Structured Activity Steps Card
            if !message.toolCalls.isEmpty {
                ToolCallActivityGroupView(
                    toolCalls: message.toolCalls,
                    accentColor: msgBrand.accentColor,
                    isTurnStreaming: message.isStreaming
                )
            }

            // 3. Clean Editorial Markdown Body
            if !message.text.isEmpty {
                MarkdownContentView(
                    text: message.text,
                    isStreaming: message.isStreaming,
                    accentColor: msgBrand.accentColor
                )
            } else if message.isStreaming && message.thinking.isEmpty && message.toolCalls.isEmpty {
                HStack(spacing: 7) {
                    ProgressView().controlSize(.mini).scaleEffect(0.75)
                    Text("正在思考…")
                        .font(.system(size: 12.2))
                        .foregroundStyle(DeskTheme.textTertiary)
                }
                .padding(.vertical, 4)
            }

            // 4. Edited Files Artifact Card
            if !message.changedFiles.isEmpty {
                ChangedFilesCard(files: message.changedFiles, onOpenDiff: onOpenDiff)
            }

            // 5. Restrained Action & Telemetry Row
            if !message.isStreaming && !message.text.isEmpty {
                HStack(spacing: 10) {
                    HStack(spacing: 4) {
                        Button {
                            let pb = NSPasteboard.general
                            pb.clearContents()
                            pb.setString(message.text, forType: .string)
                            didCopyText = true
                            Task {
                                try? await Task.sleep(for: .seconds(1.3))
                                didCopyText = false
                            }
                        } label: {
                            Label(didCopyText ? "已复制" : "复制", systemImage: didCopyText ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(didCopyText ? DeskTheme.green : DeskTheme.textTertiary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3.5)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.035)))
                        }
                        .buttonStyle(.plain)

                        Button {
                            onCrossReview()
                        } label: {
                            Label("交叉审查", systemImage: "checkmark.shield")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(DeskTheme.textTertiary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3.5)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.035)))
                        }
                        .buttonStyle(.plain)
                        .disabled(!canCrossReview)
                        .help("将此回答与当前代码改动交给另一引擎独立复核")
                    }

                    Spacer()

                    if let usage = message.usage, usage.totalTokens > 0 {
                        HStack(spacing: 6) {
                            Text("\(DeskTheme.formatTokenCount(usage.inputTokens)) in")
                            if let pct = usage.cacheHitPercent {
                                Text("· \(pct)% cached")
                                    .foregroundStyle(DeskTheme.green.opacity(0.8))
                            }
                            Text("· \(DeskTheme.formatTokenCount(usage.outputTokens)) out")
                        }
                        .font(.system(size: 10.2, design: .monospaced))
                        .foregroundStyle(DeskTheme.textTertiary)
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    // Antigravity Step Gate / Handoff Transition Card
    @ViewBuilder
    private var handoffRow: some View {
        if let info = message.handoff {
            let tint: Color = {
                switch info.verdict {
                case .approved: return DeskTheme.green
                case .changesRequested: return DeskTheme.amber
                case .info, nil: return DeskTheme.blue
                }
            }()

            HStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(tint)
                    .frame(width: 3)

                HStack(spacing: 10) {
                    HStack(spacing: 5) {
                        BrandLogoView(brand: info.fromBrand, size: 12.5)
                        Text(info.fromLabel)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(DeskTheme.textPrimary)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(DeskTheme.textTertiary)
                        BrandLogoView(brand: info.toBrand, size: 12.5)
                        Text(info.toLabel)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(DeskTheme.textPrimary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.05)))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(info.stageTitle)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(tint)
                        Text(info.detail)
                            .font(.system(size: 11))
                            .foregroundStyle(DeskTheme.textSecondary)
                            .lineLimit(2)
                    }

                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
            }
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(DeskTheme.cardFill)
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(DeskTheme.hairline, lineWidth: 0.8)
                    )
            )
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
    }

    private var errorRow: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12.5))
                .foregroundStyle(DeskTheme.red)
                .padding(.top, 1)
            Text(message.text)
                .font(.system(size: 12.5))
                .foregroundStyle(DeskTheme.textPrimary)
                .textSelection(.enabled)
            Spacer()
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(DeskTheme.red.opacity(0.09))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(DeskTheme.red.opacity(0.32), lineWidth: 0.8)
                )
        )
    }
}

// MARK: - Antigravity Whisper-Quiet Thinking Disclosure (`Thought for 3.2s ▸`)

private struct ThinkingDisclosureView: View {
    let thinking: String
    let isActive: Bool
    let duration: TimeInterval?
    @Binding var isExpanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    if isActive {
                        ProgressView()
                            .controlSize(.mini)
                            .scaleEffect(0.6)
                    }
                    Text(headerTitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DeskTheme.textSecondary)
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(DeskTheme.textTertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                HStack(alignment: .top, spacing: 11) {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(DeskTheme.borderStrong)
                        .frame(width: 2)

                    ScrollView {
                        Text(thinking)
                            .font(.system(size: 12.2, weight: .regular))
                            .lineSpacing(4)
                            .foregroundStyle(DeskTheme.textSecondary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 240)
                }
                .padding(.leading, 3)
            }
        }
    }

    private var headerTitle: String {
        if isActive {
            return "Thinking…"
        }
        if let duration {
            return String(format: "Thought for %.1fs", duration)
        }
        return "Thought process"
    }
}

// MARK: - Antigravity Structured Activity Steps Group

private struct ToolCallActivityGroupView: View {
    let toolCalls: [ACPToolCallItem]
    let accentColor: Color
    let isTurnStreaming: Bool

    @State private var isExpanded: Bool = true

    private var hasRunningTool: Bool {
        toolCalls.contains { $0.status == .inProgress || $0.status == .pending }
    }

    private var summaryTitle: String {
        if let active = toolCalls.last(where: { $0.status == .inProgress || $0.status == .pending }) {
            return "\(active.compactLabel)…"
        }
        return "已执行 \(toolCalls.count) 个步骤"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 7) {
                    if hasRunningTool {
                        ProgressView()
                            .controlSize(.mini)
                            .scaleEffect(0.62)
                    } else if toolCalls.contains(where: { $0.status == .failed }) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(DeskTheme.amber)
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(DeskTheme.green)
                    }

                    Text(summaryTitle)
                        .font(.system(size: 11.8, weight: .medium))
                        .foregroundStyle(DeskTheme.textSecondary)
                        .lineLimit(1)

                    Spacer()

                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(DeskTheme.textTertiary)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 7.5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                Rectangle().fill(DeskTheme.hairline).frame(height: 0.6)

                VStack(spacing: 0) {
                    ForEach(Array(toolCalls.enumerated()), id: \.element.id) { idx, tool in
                        ToolActivityRow(tool: tool, accentColor: accentColor)
                        if idx < toolCalls.count - 1 {
                            Rectangle()
                                .fill(DeskTheme.hairline.opacity(0.6))
                                .frame(height: 0.5)
                                .padding(.leading, 30)
                        }
                    }
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(DeskTheme.cardFill)
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(DeskTheme.hairline, lineWidth: 0.8)
                )
        )
        .onAppear {
            // Auto-collapse long completed tool lists on historical replay
            if !isTurnStreaming && toolCalls.count > 4 {
                isExpanded = false
            }
        }
    }
}

private struct ToolActivityRow: View {
    let tool: ACPToolCallItem
    let accentColor: Color
    @State private var showDetail = false
    @State private var isHovered = false

    var body: some View {
        Button {
            showDetail.toggle()
        } label: {
            HStack(spacing: 8) {
                Group {
                    if tool.status == .inProgress || tool.status == .pending {
                        ProgressView()
                            .controlSize(.mini)
                            .scaleEffect(0.55)
                    } else if tool.status == .failed {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(DeskTheme.red)
                    } else {
                        Image(systemName: tool.sfSymbolName)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(DeskTheme.textTertiary)
                    }
                }
                .frame(width: 14)

                Text(tool.displayVerb)
                    .font(.system(size: 11.2, weight: .medium))
                    .foregroundStyle(DeskTheme.textSecondary)

                Text(tool.detail.isEmpty ? (tool.title.isEmpty ? tool.name : tool.title) : tool.detail)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(DeskTheme.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(isHovered ? DeskTheme.textSecondary : DeskTheme.textTertiary.opacity(0.45))
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(isHovered ? DeskTheme.surfaceHover.opacity(0.65) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .popover(isPresented: $showDetail, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 7) {
                    Image(systemName: tool.sfSymbolName)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(accentColor)
                    Text(tool.name.isEmpty ? tool.displayVerb : tool.name)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(DeskTheme.textPrimary)
                    Spacer()
                    Text(tool.status.rawValue)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(tool.status == .failed ? DeskTheme.red : (tool.status == .completed ? DeskTheme.green : DeskTheme.amber))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.06)))
                }

                if !tool.rawArguments.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("参数 / 命令")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(DeskTheme.textTertiary)
                        ScrollView {
                            Text(tool.rawArguments)
                                .font(.system(size: 10.8, design: .monospaced))
                                .foregroundStyle(DeskTheme.textPrimary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }
                        .frame(maxHeight: 110)
                        .padding(7)
                        .background(RoundedRectangle(cornerRadius: 6).fill(DeskTheme.codeBackground))
                    }
                }

                if !tool.outputSummary.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("执行输出")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(DeskTheme.textTertiary)
                        ScrollView {
                            Text(tool.outputSummary)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(DeskTheme.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }
                        .frame(maxHeight: 150)
                        .padding(7)
                        .background(RoundedRectangle(cornerRadius: 6).fill(DeskTheme.codeBackground))
                    }
                }

                if !tool.filePaths.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("涉及路径")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(DeskTheme.textTertiary)
                        ForEach(tool.filePaths.prefix(6), id: \.self) { p in
                            Text(p)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(DeskTheme.textSecondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .textSelection(.enabled)
                        }
                    }
                }
            }
            .padding(12)
            .frame(width: 360)
            .background(DeskTheme.popoverSurface)
        }
    }
}

// MARK: - Antigravity Files Edited Artifact Card

private struct ChangedFilesCard: View {
    let files: [ChangedFileRecord]
    let onOpenDiff: (String?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DeskTheme.green)
                Text("已修改 \(files.count) 个文件")
                    .font(.system(size: 11.8, weight: .semibold))
                    .foregroundStyle(DeskTheme.textPrimary)
                Spacer()
                Button("Review Diff") {
                    onOpenDiff(nil)
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(DeskTheme.blue)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 5).fill(DeskTheme.blue.opacity(0.12)))
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)

            Rectangle().fill(DeskTheme.hairline).frame(height: 0.6)

            VStack(spacing: 2) {
                ForEach(files) { file in
                    HStack(spacing: 8) {
                        Text(file.isCreated ? "A" : "M")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(file.isCreated ? DeskTheme.green : DeskTheme.amber)
                            .frame(width: 14)

                        Text(file.fileName)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(DeskTheme.textPrimary)
                            .lineLimit(1)

                        Text(file.path)
                            .font(.system(size: 10.2, design: .monospaced))
                            .foregroundStyle(DeskTheme.textTertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        Spacer()

                        Button("打开") {
                            NSWorkspace.shared.open(file.url)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.2, weight: .medium))
                        .foregroundStyle(DeskTheme.textSecondary)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2.5)
                        .background(RoundedRectangle(cornerRadius: 4.5).fill(Color.white.opacity(0.05)))

                        Button("Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([file.url])
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.2, weight: .medium))
                        .foregroundStyle(DeskTheme.textTertiary)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2.5)
                        .background(RoundedRectangle(cornerRadius: 4.5).fill(Color.white.opacity(0.04)))
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                }
            }
            .padding(.vertical, 4)
        }
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(DeskTheme.cardFill)
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(DeskTheme.hairline, lineWidth: 0.8)
                )
        )
    }
}

// MARK: - Inline Compliance Permission Approval Card

private struct PermissionApprovalCard: View {
    let request: ACPPermissionRequest
    let onRespond: (ACPPermissionOption) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 12.5))
                    .foregroundStyle(DeskTheme.amber)
                Text("等待操作权限确认")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(DeskTheme.textPrimary)
                Spacer()
                if !request.toolName.isEmpty {
                    Text(request.toolName)
                        .font(.system(size: 10.2, design: .monospaced))
                        .foregroundStyle(DeskTheme.amber)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 5).fill(DeskTheme.amber.opacity(0.14)))
                }
            }

            Text(request.summary)
                .font(.system(size: 11.8, design: .monospaced))
                .foregroundStyle(DeskTheme.textSecondary)
                .lineLimit(3)
                .textSelection(.enabled)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 6).fill(DeskTheme.codeBackground))

            HStack(spacing: 8) {
                Spacer()
                ForEach(request.options) { opt in
                    Button {
                        onRespond(opt)
                    } label: {
                        Text(opt.localizedTitle)
                            .font(.system(size: 11.8, weight: .semibold))
                            .foregroundStyle(opt.isAllow ? Color.black.opacity(0.9) : DeskTheme.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5.5)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(opt.isAllow ? DeskTheme.textPrimary : Color.white.opacity(0.07))
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(13)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(DeskTheme.cardFill)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(DeskTheme.amber.opacity(0.38), lineWidth: 0.9)
                )
        )
    }
}

private struct AttachmentPillBadge: View {
    let attachment: ChatAttachment

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: attachment.isImage ? "photo" : "doc.text")
                .font(.system(size: 10))
                .foregroundStyle(DeskTheme.textSecondary)
            Text(attachment.fileName)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(DeskTheme.textSecondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(DeskTheme.cardFill)
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(DeskTheme.hairline, lineWidth: 0.7))
        )
    }
}

// MARK: - SwiftUI Wrap Flow Layout (macOS 14+)

struct WrapFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 6
    var verticalSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            rowHeight = max(rowHeight, size.height)
            x += size.width + horizontalSpacing
        }
        return CGSize(width: min(maxWidth, x == 0 ? 0 : maxWidth), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            rowHeight = max(rowHeight, size.height)
            x += size.width + horizontalSpacing
        }
    }
}
