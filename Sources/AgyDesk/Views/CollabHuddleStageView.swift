import AppKit
import SwiftUI

/// Grok-inspired Cute Multi-Agent Huddle Room.
/// Replaces the classic Q&A wall when Multi-Engine Collaboration is enabled:
/// - Top: Live animated trio of cute blob characters (Orange Egg Claude, Green Cloud Codex, Purple Orb Gemini)
///   that blink, bounce, track each other with their eyes, and pop live speech bubbles as they question/debate.
/// - Below: Clean Episode Cards — internal back-and-forth discussion stays compact/collapsible,
///   handing the user ONE crystal-clear Final Result Card + consolidated changed files!
struct CollabHuddleStageView: View {
    @ObservedObject var state: AppState

    private var episodes: [HuddleEpisode] {
        Self.buildEpisodes(from: state.messages)
    }

    var body: some View {
        if episodes.isEmpty && !state.isStreaming {
            // Centered Cozy Welcome Huddle Stage (like Grok Heavy's opening screen)
            ScrollView {
                VStack(spacing: 22) {
                    Spacer(minLength: 24)

                    HuddleMascotTrioStage(state: state, compact: false)

                    VStack(spacing: 6) {
                        Text("小团子议事厅已就位")
                            .font(.system(size: 21, weight: .semibold))
                            .tracking(-0.35)
                            .foregroundStyle(DeskTheme.textPrimary)

                        Text("把任务丢给它们——先互相提问、分工写代码与审查，最后只把干净结果交给你")
                            .font(.system(size: 12.2))
                            .foregroundStyle(DeskTheme.textSecondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 580)
                    }

                    ComposerView(isCenteredHero: true, state: state)

                    // Quick 1-click huddle presets
                    HStack(spacing: 8) {
                        huddleStarterPill(
                            icon: "triangle.fill",
                            title: "铁三角全员开发",
                            mode: .trioPipeline,
                            prompt: "请 Gemini 先规划架构，Codex 编码并自动编译验证，最后 Claude 严格审查并交付给我。"
                        )
                        huddleStarterPill(
                            icon: "person.3.fill",
                            title: "三方大乱斗会诊",
                            mode: .trioRoundtable,
                            prompt: "针对当前项目最值得优化的痛点，你们三个小团子先互相提问挑刺，最后给我一个最佳方案。"
                        )
                        huddleStarterPill(
                            icon: "checkmark.shield",
                            title: "审查并修复 Diff",
                            mode: .executeThenReview,
                            prompt: "请基于 @git-diff 检查当前所有未提交改动，如果有问题直接修复并再次审查确认。"
                        )
                    }
                    .padding(.horizontal, 24)

                    Spacer(minLength: 24)
                }
                .frame(maxWidth: .infinity)
                .frame(minHeight: 540)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            // Active Huddle Stage + Clean Result Cards + Bottom Composer
            VStack(spacing: 0) {
                // Compact Live Animated Mascot Stage pinned gently at the top
                HuddleMascotTrioStage(state: state, compact: true)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity)
                    .background(DeskTheme.windowBackground)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(DeskTheme.hairline).frame(height: 0.7)
                    }

                // Huddle Episodes Stream (No noisy Q&A wall — clean final deliverables!)
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 20) {
                            ForEach(episodes) { ep in
                                HuddleEpisodeCard(
                                    episode: ep,
                                    isLatestActive: state.isStreaming && ep.id == episodes.last?.id,
                                    directorBrand: state.collabConfig.director.brand,
                                    workerBrand: state.collabConfig.worker.brand,
                                    isTrioMode: state.collabConfig.mode.isTrioMode,
                                    lastVerifyResult: state.lastVerifyResult,
                                    onOpenDiff: { path in state.openDiffInspector(filePath: path) }
                                )
                                .id(ep.id)
                            }

                            if let perm = state.pendingPermission {
                                HuddlePermissionInlineCard(request: perm) { opt in
                                    state.respondToPermission(option: opt)
                                }
                                .id("huddle-permission")
                            }

                            Color.clear
                                .frame(height: 16)
                                .id("huddle-bottom")
                        }
                        .frame(maxWidth: 780)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 18)
                    }
                    .onChange(of: state.messages.count) { _, _ in
                        withAnimation(.easeOut(duration: 0.18)) {
                            proxy.scrollTo("huddle-bottom", anchor: .bottom)
                        }
                    }
                    .onChange(of: state.messages.last?.text.utf8.count) { _, _ in
                        if state.isStreaming {
                            proxy.scrollTo("huddle-bottom", anchor: .bottom)
                        }
                    }
                    .onChange(of: state.pendingPermission?.requestID) { _, newValue in
                        if newValue != nil {
                            withAnimation(.easeOut(duration: 0.2)) {
                                proxy.scrollTo("huddle-permission", anchor: .bottom)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                ComposerView(isCenteredHero: false, state: state)
            }
        }
    }

    private func huddleStarterPill(icon: String, title: String, mode: CollabWorkflowMode, prompt: String) -> some View {
        Button {
            state.collabConfig.mode = mode
            state.draftText = prompt
            state.focusSlashTrigger += 1
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DeskTheme.blue)
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(DeskTheme.textSecondary)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(
                Capsule()
                    .fill(DeskTheme.cardFill)
                    .overlay(Capsule().stroke(DeskTheme.hairline, lineWidth: 0.8))
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Group Flat Messages into Clean Huddle Episodes

    private static func buildEpisodes(from messages: [ChatMessage]) -> [HuddleEpisode] {
        var result: [HuddleEpisode] = []
        var currentUser: ChatMessage?
        var currentSteps: [ChatMessage] = []

        func flush() {
            guard let user = currentUser else { return }
            result.append(HuddleEpisode(userMessage: user, steps: currentSteps))
        }

        for msg in messages {
            if msg.role == .user {
                flush()
                currentUser = msg
                currentSteps = []
            } else {
                if currentUser == nil {
                    currentUser = ChatMessage(role: .user, text: "协同讨论任务")
                }
                currentSteps.append(msg)
            }
        }
        flush()
        return result
    }
}

// MARK: - Trio Mascot Stage (Exact Grok Huddle Formation: Orange Egg · Green Cloud · Purple Orb)

private struct HuddleMascotTrioStage: View {
    @ObservedObject var state: AppState
    let compact: Bool

    @State private var editingBlobBrand: AIBrand? = nil

    private var isTrio: Bool { state.collabConfig.mode.isTrioMode }
    private var directorBrand: AIBrand { state.collabConfig.director.brand }
    private var workerBrand: AIBrand { state.collabConfig.worker.brand }
    private var activeSpeakerBrand: AIBrand? { state.activeCollabSpeaker?.brand }

    private func slotIndex(for brand: AIBrand) -> Int {
        switch brand {
        case .claude: return 0
        case .codex:  return 1
        case .gemini: return 2
        }
    }

    private func isParticipating(_ brand: AIBrand) -> Bool {
        if isTrio { return true }
        return brand == directorBrand || brand == workerBrand
    }

    private func roleLabel(for brand: AIBrand) -> String? {
        if state.collabConfig.mode == .trioPipeline {
            switch brand {
            case .gemini: return "架构 · 规划"
            case .codex:  return "主力 · 编码"
            case .claude: return "首席 · 审查"
            }
        }
        if state.collabConfig.mode == .trioRoundtable {
            switch brand {
            case .gemini: return "架构观点"
            case .codex:  return "工程挑刺"
            case .claude: return "压轴裁决"
            }
        }
        if brand == directorBrand && brand == workerBrand {
            return "主控 & 执行"
        }
        if brand == directorBrand {
            return state.collabConfig.mode == .dualDebate ? "专家 A · 裁决" : "主控 · 审查"
        }
        if brand == workerBrand {
            return state.collabConfig.mode == .dualDebate ? "专家 B · 追问" : "主力 · 开发"
        }
        return "围观中"
    }

    private func mood(for brand: AIBrand) -> BlobMood {
        if !isParticipating(brand) {
            return .standby
        }
        if state.collabJustCompleted {
            return .celebrating
        }
        if state.isStreaming {
            if let speaker = activeSpeakerBrand {
                if speaker == brand {
                    let hasRunningTool = state.messages.last?.toolCalls.contains(where: { $0.status == .inProgress }) ?? false
                    return (hasRunningTool || state.isRunningVerify) ? .working : .speaking
                } else {
                    return .listening
                }
            }
            return .listening
        }
        return .idle
    }

    private func gazeX(for brand: AIBrand) -> CGFloat {
        let myIdx = slotIndex(for: brand)
        if let speaker = activeSpeakerBrand {
            let spIdx = slotIndex(for: speaker)
            if spIdx == myIdx {
                if isTrio { return myIdx == 0 ? 0.65 : (myIdx == 2 ? -0.65 : 0.25) }
                let partner = (brand == directorBrand) ? workerBrand : directorBrand
                let pIdx = slotIndex(for: partner)
                return pIdx < myIdx ? -0.65 : (pIdx > myIdx ? 0.65 : 0)
            }
            return spIdx < myIdx ? -1.0 : 1.0
        }
        switch brand {
        case .claude: return 0.35
        case .codex:  return 0.25
        case .gemini: return -0.75
        }
    }

    private func speechSnippet(for brand: AIBrand) -> String? {
        if state.collabJustCompleted {
            let celebrator: AIBrand = isTrio ? .claude : directorBrand
            if brand == celebrator {
                return "搞定啦！最终结果已呈上 ✨"
            }
        }
        guard state.isStreaming, activeSpeakerBrand == brand else { return nil }
        if !state.activeCollabSpeechSnippet.isEmpty {
            return state.activeCollabSpeechSnippet
        }
        return state.collabPhaseLabel.isEmpty ? "正在思考…" : state.collabPhaseLabel
    }

    var body: some View {
        let baseSize: CGFloat = compact ? 52 : 82

        VStack(spacing: compact ? 6 : 12) {
            // The 3 Cute Blobs Huddled Together — click ANY blob to configure its exact model!
            HStack(alignment: .bottom, spacing: compact ? 16 : 24) {
                blobCell(brand: .claude, name: "Claude", size: baseSize * 0.92)
                blobCell(brand: .codex, name: "Codex", size: baseSize * 1.12)
                blobCell(brand: .gemini, name: "Gemini", size: baseSize * 0.96)
            }
            .padding(.horizontal, 20)

            // Compact Control & Live Status Pill under the Trio
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: state.collabConfig.mode.icon)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(DeskTheme.blue)
                    Text(state.collabConfig.mode.shortTitle)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DeskTheme.textPrimary)
                }

                if state.isStreaming && !state.collabPhaseLabel.isEmpty {
                    Text("·").foregroundStyle(DeskTheme.textTertiary)
                    HStack(spacing: 5) {
                        ProgressView().controlSize(.mini).scaleEffect(0.55)
                        Text(state.collabPhaseLabel)
                            .font(.system(size: 10.8, weight: .medium))
                            .foregroundStyle(DeskTheme.amber)
                            .lineLimit(1)
                    }
                    if !state.pendingInterjections.isEmpty {
                        Text("· 已排队 \(state.pendingInterjections.count) 条插话")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(DeskTheme.blue)
                    }
                } else {
                    Text("·").foregroundStyle(DeskTheme.textTertiary)
                    Text("点任意团子可换具体模型")
                        .font(.system(size: 10.2))
                        .foregroundStyle(DeskTheme.textTertiary)

                    if !isTrio {
                        Text("·").foregroundStyle(DeskTheme.textTertiary)
                        Button {
                            state.swapCollabRoles()
                        } label: {
                            Label("互换", systemImage: "arrow.left.arrow.right")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(DeskTheme.blue)
                        }
                        .buttonStyle(.plain)
                        .disabled(state.isStreaming)
                    }

                    Text("·").foregroundStyle(DeskTheme.textTertiary)
                    Button("切换模式") {
                        state.showCollabPopover = true
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(DeskTheme.blue)
                    .disabled(state.isStreaming)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(DeskTheme.cardFill)
                    .overlay(Capsule().stroke(DeskTheme.hairline, lineWidth: 0.8))
            )
        }
    }

    private func blobCell(brand: AIBrand, name: String, size: CGFloat) -> some View {
        AgentBlobMascotView(
            brand: brand,
            mood: mood(for: brand),
            gazeX: gazeX(for: brand),
            size: size,
            roleTag: roleLabel(for: brand),
            nameLabel: name,
            modelBadge: state.activeModelBadge(for: brand),
            speechSnippet: speechSnippet(for: brand),
            onTap: {
                guard !state.isStreaming else { return }
                editingBlobBrand = brand
            }
        )
        .help("点击配置 \(name) 小团子的具体模型与参数")
        .popover(
            isPresented: Binding(
                get: { editingBlobBrand == brand },
                set: { if !$0 && editingBlobBrand == brand { editingBlobBrand = nil } }
            ),
            arrowEdge: .bottom
        ) {
            BlobModelConfigPopover(state: state, brand: brand) {
                editingBlobBrand = nil
            }
        }
    }
}

// MARK: - Per-Blob Model & Personality Config Popover (Click Any Blob!)

private struct BlobModelConfigPopover: View {
    @ObservedObject var state: AppState
    let brand: AIBrand
    let onDismiss: () -> Void

    @State private var customModelDraft: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                BrandLogoView(brand: brand, size: 16)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(brand.displayName) 小团子模型配置")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(DeskTheme.textPrimary)
                    Text("当前：\(state.activeModelBadge(for: brand))")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(DeskTheme.textTertiary)
                }
                Spacer()
            }

            Rectangle().fill(DeskTheme.hairline).frame(height: 0.7)

            switch brand {
            case .gemini:
                if !state.agyGeminiModels.isEmpty {
                    Text("选择 Antigravity Gemini 模型")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(DeskTheme.textTertiary)
                    ForEach(state.agyGeminiModels) { choice in
                        let selected = state.preferredAgyGeminiModelId.isEmpty
                            ? (choice.value == state.agyGeminiModels.first?.value)
                            : (choice.value == state.preferredAgyGeminiModelId)
                        PopoverOptionRow(
                            title: choice.name,
                            isSelected: selected,
                            accentColor: AIBrand.gemini.accentColor
                        ) {
                            BrandLogoView(brand: .gemini, size: 14)
                        } action: {
                            state.preferredAgyGeminiModelId = choice.value
                            onDismiss()
                        }
                    }
                } else {
                    Text("等待 Antigravity 引擎就绪后自动拉取 Gemini 型号列表")
                        .font(.system(size: 11.2))
                        .foregroundStyle(DeskTheme.textSecondary)
                }

            case .codex:
                Text("选择 OpenAI Codex 模型")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(DeskTheme.textTertiary)

                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(AppState.codexModelChoices, id: \.value) { item in
                            PopoverOptionRow(
                                title: item.name,
                                subtitle: item.desc,
                                isSelected: state.selectedCodexModel == item.value,
                                accentColor: AIBrand.codex.accentColor
                            ) {
                                BrandLogoView(brand: .codex, size: 14)
                            } action: {
                                state.selectedCodexModel = item.value
                            }
                        }
                    }
                }
                .frame(maxHeight: 200)

                // Codex Reasoning Effort selector
                VStack(alignment: .leading, spacing: 5) {
                    Text("推理强度 (model_reasoning_effort)")
                        .font(.system(size: 10.2, weight: .semibold))
                        .foregroundStyle(DeskTheme.textTertiary)
                    HStack(spacing: 4) {
                        ForEach(AppState.codexEffortChoices, id: \.value) { eff in
                            let sel = state.selectedCodexEffort == eff.value
                            Button(eff.name) {
                                state.selectedCodexEffort = eff.value
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.2, weight: sel ? .semibold : .regular))
                            .foregroundStyle(sel ? Color.black.opacity(0.9) : DeskTheme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 6).fill(sel ? AIBrand.codex.accentColor : Color.white.opacity(0.05)))
                        }
                    }
                }

                // Custom model ID input
                HStack(spacing: 6) {
                    TextField("自定义模型 ID，如 gpt-5.4-mini", text: $customModelDraft)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(DeskTheme.textPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(DeskTheme.windowBackground))
                    Button("应用") {
                        let m = customModelDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !m.isEmpty {
                            state.selectedCodexModel = m
                            customModelDraft = ""
                            onDismiss()
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(AIBrand.codex.accentColor)
                }

            case .claude:
                if state.claudeCodeStatus.isAvailable {
                    Toggle("优先使用独立 Claude Code CLI", isOn: $state.preferClaudeCLIForTrio)
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .font(.system(size: 11))
                }

                if state.preferClaudeCLIForTrio && state.claudeCodeStatus.isAvailable {
                    Text("Claude Code CLI 模型")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(DeskTheme.textTertiary)
                    ForEach(AppState.claudeCodeModelChoices, id: \.value) { item in
                        PopoverOptionRow(
                            title: item.name,
                            subtitle: item.desc,
                            isSelected: state.selectedClaudeCodeModel == item.value,
                            accentColor: AIBrand.claude.accentColor
                        ) {
                            BrandLogoView(brand: .claude, size: 14)
                        } action: {
                            state.selectedClaudeCodeModel = item.value
                            onDismiss()
                        }
                    }
                } else if !state.agyClaudeModels.isEmpty {
                    Text("选择 Antigravity Claude 模型")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(DeskTheme.textTertiary)
                    ForEach(state.agyClaudeModels) { choice in
                        let selected = state.preferredAgyClaudeModelId.isEmpty
                            ? (choice.value == state.agyClaudeModels.first?.value)
                            : (choice.value == state.preferredAgyClaudeModelId)
                        PopoverOptionRow(
                            title: choice.name,
                            isSelected: selected,
                            accentColor: AIBrand.claude.accentColor
                        ) {
                            BrandLogoView(brand: .claude, size: 14)
                        } action: {
                            state.preferredAgyClaudeModelId = choice.value
                            onDismiss()
                        }
                    }
                } else {
                    Text("等待 Antigravity 引擎就绪，或安装 `claude` CLI")
                        .font(.system(size: 11.2))
                        .foregroundStyle(DeskTheme.textSecondary)
                }

                // Review style preset
                VStack(alignment: .leading, spacing: 5) {
                    Text("审查官性格风格")
                        .font(.system(size: 10.2, weight: .semibold))
                        .foregroundStyle(DeskTheme.textTertiary)
                    HStack(spacing: 4) {
                        ForEach(ReviewStylePreset.allCases) { style in
                            let sel = state.collabConfig.reviewStyle == style
                            Button(style.title) {
                                state.collabConfig.reviewStyle = style
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.2, weight: sel ? .semibold : .regular))
                            .foregroundStyle(sel ? DeskTheme.accentButtonForeground : DeskTheme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 6).fill(sel ? AIBrand.claude.accentColor : DeskTheme.pillFill))
                        }
                    }
                }
            }
        }
        .padding(12)
        .frame(width: 296)
        .background(DeskTheme.popoverSurface)
    }
}

// MARK: - Huddle Episode Model & Card (Collapsed Internal Discussion + Prominent Final Result!)

private struct HuddleEpisode: Identifiable {
    let userMessage: ChatMessage
    let steps: [ChatMessage]

    var id: UUID { userMessage.id }

    var assistantSteps: [ChatMessage] {
        steps.filter { $0.role == .assistant }
    }

    var errorSteps: [ChatMessage] {
        steps.filter { $0.role == .error }
    }

    /// The single clean final deliverable message to present to the user.
    var finalResultMessage: ChatMessage? {
        if let marked = assistantSteps.last(where: { $0.isCollabFinalResult && !$0.isStreaming }) {
            return marked
        }
        // Fallback when finished: last non-streaming assistant message
        if let last = assistantSteps.last, !last.isStreaming {
            return last
        }
        return nil
    }

    /// All intermediate discussion steps (excluding the final deliverable card once ready).
    var discussionSteps: [ChatMessage] {
        if let final = finalResultMessage {
            return steps.filter { $0.id != final.id && $0.role != .error }
        }
        return steps.filter { $0.role != .error }
    }

    /// Consolidated list of every file changed across all agents in this episode.
    var allChangedFiles: [ChangedFileRecord] {
        var map: [String: ChangedFileRecord] = [:]
        var order: [String] = []
        for msg in assistantSteps {
            for f in msg.changedFiles {
                if var existing = map[f.path] {
                    existing.editCount += f.editCount
                    map[f.path] = existing
                } else {
                    map[f.path] = f
                    order.append(f.path)
                }
            }
        }
        return order.compactMap { map[$0] }
    }
}

private struct HuddleEpisodeCard: View {
    let episode: HuddleEpisode
    let isLatestActive: Bool
    let directorBrand: AIBrand
    let workerBrand: AIBrand
    let isTrioMode: Bool
    let lastVerifyResult: VerifyRunResult?
    let onOpenDiff: (String?) -> Void

    @State private var showInternalDiscussion: Bool = false
    @State private var copiedResult: Bool = false

    private var discussionTurnCount: Int {
        episode.assistantSteps.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 1. Compact User Goal Header (Not a giant chat bubble — crisp mission bar)
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "target")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DeskTheme.blue)
                    .padding(.top, 2)

                Text(episode.userMessage.text)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(DeskTheme.textPrimary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(DeskTheme.userPromptSurface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(DeskTheme.borderSubtle, lineWidth: 0.8)
                    )
            )

            // 2. Internal Mutual-Questioning & Discussion Drawer
            //    - While running: shows compact live mini-timeline of them questioning each other
            //    - Once finished: collapses neatly into 1 crisp toggle bar so ONLY the final result shines!
            if !episode.discussionSteps.isEmpty || isLatestActive {
                VStack(alignment: .leading, spacing: 0) {
                    Button {
                        guard !isLatestActive else { return }
                        withAnimation(.easeInOut(duration: 0.18)) {
                            showInternalDiscussion.toggle()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if isLatestActive {
                                ProgressView().controlSize(.mini).scaleEffect(0.6)
                            } else {
                                HStack(spacing: -4) {
                                    Circle().fill(directorBrand.accentColor).frame(width: 9, height: 9)
                                    Circle().fill(workerBrand.accentColor).frame(width: 9, height: 9)
                                }
                            }

                            Text(
                                isLatestActive
                                    ? "小团子们正在内部互相提问与协作（第 \(max(1, discussionTurnCount)) 步）…"
                                    : "内部讨论已完成（共 \(max(1, discussionTurnCount)) 轮互相追问与审查）"
                            )
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(DeskTheme.textSecondary)

                            Spacer()

                            if !isLatestActive {
                                Text(showInternalDiscussion ? "收起" : "查看讨论过程")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(DeskTheme.textTertiary)
                                Image(systemName: showInternalDiscussion ? "chevron.down" : "chevron.right")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(DeskTheme.textTertiary)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8.5)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if showInternalDiscussion || isLatestActive {
                        Rectangle().fill(DeskTheme.hairline).frame(height: 0.6)

                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(episode.discussionSteps) { step in
                                HuddleInternalStepRow(step: step)
                            }
                        }
                        .padding(11)
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(DeskTheme.cardFill)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(DeskTheme.hairline, lineWidth: 0.8)
                        )
                )
            }

            // 3. Prominent Clean Final Deliverable Card (The Result for YOU!)
            if let finalMsg = episode.finalResultMessage, !isLatestActive {
                finalResultCard(finalMsg)
            }

            // 4. Error Notice if any
            ForEach(episode.errorSteps) { err in
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(DeskTheme.red)
                    Text(err.text)
                        .font(.system(size: 12.2))
                        .foregroundStyle(DeskTheme.textPrimary)
                        .textSelection(.enabled)
                    Spacer()
                }
                .padding(11)
                .background(
                    RoundedRectangle(cornerRadius: 9)
                        .fill(DeskTheme.red.opacity(0.09))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(DeskTheme.red.opacity(0.32), lineWidth: 0.8))
                )
            }
        }
    }

    private func finalResultCard(_ msg: ChatMessage) -> some View {
        let cleanedBody = cleanVerdictMarkers(from: msg.text)

        return VStack(alignment: .leading, spacing: 12) {
            // Final Result Header
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DeskTheme.green)

                Text("最终交付结果")
                    .font(.system(size: 12.8, weight: .semibold))
                    .foregroundStyle(DeskTheme.textPrimary)

                HStack(spacing: 4) {
                    if isTrioMode {
                        BrandLogoView(brand: .gemini, size: 11.5)
                        BrandLogoView(brand: .codex, size: 11.5)
                        BrandLogoView(brand: .claude, size: 11.5)
                    } else {
                        BrandLogoView(brand: directorBrand, size: 12)
                        Text("×")
                            .font(.system(size: 9.5))
                            .foregroundStyle(DeskTheme.textTertiary)
                        BrandLogoView(brand: workerBrand, size: 12)
                    }
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(Color.white.opacity(0.05)))

                if let v = lastVerifyResult, !v.command.isEmpty {
                    Text(v.succeeded ? "✅ 验证通过" : "⚠️ 验证 exit \(v.exitCode)")
                        .font(.system(size: 9.8, weight: .medium, design: .monospaced))
                        .foregroundStyle(v.succeeded ? DeskTheme.green : DeskTheme.amber)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 5).fill((v.succeeded ? DeskTheme.green : DeskTheme.amber).opacity(0.12)))
                }

                Spacer()

                let changedFiles = episode.allChangedFiles
                if !changedFiles.isEmpty {
                    Button {
                        onOpenDiff(nil)
                    } label: {
                        Label("Diff (\(changedFiles.count))", systemImage: "arrow.triangle.branch")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(DeskTheme.blue)
                            .padding(.horizontal, 7.5)
                            .padding(.vertical, 3.5)
                            .background(RoundedRectangle(cornerRadius: 6).fill(DeskTheme.blue.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    exportMarkdown(title: episode.userMessage.text, body: cleanedBody)
                } label: {
                    Label("导出", systemImage: "square.and.arrow.up")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(DeskTheme.textSecondary)
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 3.5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(DeskTheme.pillFill))
                }
                .buttonStyle(.plain)
                .help("将最终交付结果导出为 Markdown 文件")

                Button {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(cleanedBody, forType: .string)
                    copiedResult = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.3))
                        copiedResult = false
                    }
                } label: {
                    Label(copiedResult ? "已复制" : "复制", systemImage: copiedResult ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(copiedResult ? DeskTheme.green : DeskTheme.textSecondary)
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 3.5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(DeskTheme.pillFill))
                }
                .buttonStyle(.plain)
            }

            Rectangle().fill(DeskTheme.hairline).frame(height: 0.7)

            // Crisp Final Markdown Body
            MarkdownContentView(
                text: cleanedBody,
                isStreaming: false
            )
            .equatable()

            // Consolidated Changed Files Strip (if any edits happened during the huddle)
            let changedFilesList = episode.allChangedFiles
            if !changedFilesList.isEmpty {
                Rectangle().fill(DeskTheme.hairline).frame(height: 0.6)
                VStack(alignment: .leading, spacing: 5) {
                    Text("本轮协同修改的文件 (\(changedFilesList.count))")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DeskTheme.textSecondary)

                    WrapFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                        ForEach(changedFilesList) { file in
                            Button {
                                NSWorkspace.shared.open(file.url)
                            } label: {
                                HStack(spacing: 5) {
                                    Text(file.isCreated ? "A" : "M")
                                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(file.isCreated ? DeskTheme.green : DeskTheme.amber)
                                    Text(file.fileName)
                                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                                        .foregroundStyle(DeskTheme.textPrimary)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(DeskTheme.pillFill)
                                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(DeskTheme.hairline, lineWidth: 0.6))
                                )
                            }
                            .buttonStyle(.plain)
                            .help("点击打开 \(file.path)")
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(DeskTheme.elevatedSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(DeskTheme.green.opacity(0.32), lineWidth: 0.9)
                )
        )
    }

    private func exportMarkdown(title: String, body: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "AGYSpark-Result.md"
        panel.allowedContentTypes = [.plainText]
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            let doc = "# 任务目标\n\n\(title)\n\n---\n\n# 最终交付结果\n\n\(body)\n"
            try? doc.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private func cleanVerdictMarkers(from raw: String) -> String {
        raw
            .replacingOccurrences(of: "[VERDICT: APPROVE]", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "[VERDICT:APPROVE]", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "[VERDICT: REQUEST_CHANGES]", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "[VERDICT:REQUEST_CHANGES]", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Single Compact Internal Discussion Step (Expandable on Click)

private struct HuddleInternalStepRow: View {
    let step: ChatMessage
    @State private var isExpanded = false

    var body: some View {
        if step.role == .handoff, let info = step.handoff {
            HStack(spacing: 6) {
                Image(systemName: "arrow.turn.down.right")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(DeskTheme.textTertiary)
                Text("\(info.fromLabel) → \(info.toLabel)：\(info.stageTitle)")
                    .font(.system(size: 10.8, weight: .medium))
                    .foregroundStyle(info.verdict == .approved ? DeskTheme.green : (info.verdict == .changesRequested ? DeskTheme.amber : DeskTheme.textSecondary))
                Spacer()
            }
            .padding(.leading, 8)
            .padding(.vertical, 1)
        } else if step.role == .assistant {
            let msgBrand = step.brandOverride ?? AIBrand.resolve(modelName: step.modelName)
            let previewLine = step.text
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            VStack(alignment: .leading, spacing: 6) {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        isExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 7) {
                        BrandLogoView(brand: msgBrand, size: 13)
                        Text(step.agentRoleBadge ?? msgBrand.displayName)
                            .font(.system(size: 11.2, weight: .semibold))
                            .foregroundStyle(DeskTheme.textPrimary)

                        if step.isStreaming {
                            ProgressView().controlSize(.mini).scaleEffect(0.55)
                        }

                        if !step.toolCalls.isEmpty {
                            Text("\(step.toolCalls.count) 步工具")
                                .font(.system(size: 9.8, design: .monospaced))
                                .foregroundStyle(DeskTheme.textTertiary)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.05)))
                        }

                        Spacer()

                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(DeskTheme.textTertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if !isExpanded {
                    if !previewLine.isEmpty {
                        Text(previewLine)
                            .font(.system(size: 11.5))
                            .foregroundStyle(DeskTheme.textTertiary)
                            .lineLimit(2)
                    } else if step.isStreaming {
                        Text("正在思考与整理发言…")
                            .font(.system(size: 11.2))
                            .foregroundStyle(DeskTheme.textTertiary)
                    }
                } else {
                    if !step.text.isEmpty {
                        MarkdownContentView(
                            text: step.text,
                            isStreaming: step.isStreaming
                        )
                        .equatable()
                        .padding(.top, 2)
                    }
                }
            }
            .padding(9)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(DeskTheme.windowBackground.opacity(0.75))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(step.isStreaming ? msgBrand.accentColor.opacity(0.35) : DeskTheme.hairline, lineWidth: 0.7)
                    )
            )
        }
    }
}

private struct HuddlePermissionInlineCard: View {
    let request: ACPPermissionRequest
    let onRespond: (ACPPermissionOption) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                Image(systemName: "hand.raised.fill")
                    .foregroundStyle(DeskTheme.amber)
                Text("小团子请求你的操作授权")
                    .font(.system(size: 12.2, weight: .semibold))
                    .foregroundStyle(DeskTheme.textPrimary)
                Spacer()
                if !request.toolName.isEmpty {
                    Text(request.toolName)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(DeskTheme.amber)
                }
            }

            Text(request.summary)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(DeskTheme.textSecondary)
                .lineLimit(3)

            HStack(spacing: 8) {
                Spacer()
                ForEach(request.options) { opt in
                    Button(opt.localizedTitle) {
                        onRespond(opt)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(opt.isAllow ? DeskTheme.invertedText : DeskTheme.textPrimary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(opt.isAllow ? DeskTheme.textPrimary : DeskTheme.pillFill)
                    )
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(DeskTheme.cardFill)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(DeskTheme.amber.opacity(0.4), lineWidth: 0.9))
        )
    }
}
