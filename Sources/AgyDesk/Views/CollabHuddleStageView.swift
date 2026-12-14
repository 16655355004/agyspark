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

                        Text("把任务丢给它们——它们会先互相提问、分工写代码、交叉审查，最后直接把干净的最终结果交给你")
                            .font(.system(size: 12.2))
                            .foregroundStyle(DeskTheme.textSecondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 520)
                    }

                    ComposerView(isCenteredHero: true, state: state)

                    // Quick 1-click huddle presets
                    HStack(spacing: 8) {
                        huddleStarterPill(
                            icon: "person.2.wave.2",
                            title: "互相追问辩论方案",
                            mode: .dualDebate,
                            prompt: "帮我评估一下当前项目最值得重构的一个痛点，你们先互相提问挑刺，最后给我一个最佳方案。"
                        )
                        huddleStarterPill(
                            icon: "arrow.triangle.2.circlepath",
                            title: "指挥分工写代码并送审",
                            mode: .planExecuteReview,
                            prompt: "请先梳理清楚改动方案再动手实现，写完后严格审查 Git Diff，确保无 Bug 后交付给我。"
                        )
                        huddleStarterPill(
                            icon: "checkmark.shield",
                            title: "审查当前工作区改动",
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
                    .onChange(of: state.messages.last?.text.count) { _, _ in
                        if state.isStreaming {
                            proxy.scrollTo("huddle-bottom", anchor: .bottom)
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

    private var directorBrand: AIBrand { state.collabConfig.director.brand }
    private var workerBrand: AIBrand { state.collabConfig.worker.brand }
    private var activeSpeakerBrand: AIBrand? { state.activeCollabSpeaker?.brand }

    /// Left = Claude (0), Center = Codex (1), Right = Gemini (2) — matching Image 2's iconic silhouette trio!
    private func slotIndex(for brand: AIBrand) -> Int {
        switch brand {
        case .claude: return 0
        case .codex:  return 1
        case .gemini: return 2
        }
    }

    private func isParticipating(_ brand: AIBrand) -> Bool {
        brand == directorBrand || brand == workerBrand
    }

    private func roleLabel(for brand: AIBrand) -> String? {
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
                    return hasRunningTool ? .working : .speaking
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
                // Speaker looks toward its partner!
                let partner = (brand == directorBrand) ? workerBrand : directorBrand
                let pIdx = slotIndex(for: partner)
                return pIdx < myIdx ? -0.65 : (pIdx > myIdx ? 0.65 : 0)
            }
            return spIdx < myIdx ? -1.0 : 1.0
        }
        // Idle cute glance toward the center cloud (just like Image 2!)
        switch brand {
        case .claude: return 0.35
        case .codex:  return 0.25
        case .gemini: return -0.75
        }
    }

    private func speechSnippet(for brand: AIBrand) -> String? {
        if state.collabJustCompleted && brand == directorBrand {
            return "讨论搞定啦！结果已整理好 ✨"
        }
        guard state.isStreaming, activeSpeakerBrand == brand else { return nil }
        if !state.activeCollabSpeechSnippet.isEmpty {
            return state.activeCollabSpeechSnippet
        }
        return state.collabPhaseLabel.isEmpty ? "正在思考…" : state.collabPhaseLabel
    }

    var body: some View {
        let baseSize: CGFloat = compact ? 54 : 84

        VStack(spacing: compact ? 6 : 12) {
            // The 3 Cute Blobs Huddled Together!
            HStack(alignment: .bottom, spacing: compact ? 18 : 26) {
                // Left: Orange Egg (Claude)
                AgentBlobMascotView(
                    brand: .claude,
                    mood: mood(for: .claude),
                    gazeX: gazeX(for: .claude),
                    size: baseSize * 0.92,
                    roleTag: roleLabel(for: .claude),
                    nameLabel: "Claude",
                    speechSnippet: speechSnippet(for: .claude)
                )

                // Center: Big Fluffy Green Cloud (Codex)
                AgentBlobMascotView(
                    brand: .codex,
                    mood: mood(for: .codex),
                    gazeX: gazeX(for: .codex),
                    size: baseSize * 1.12,
                    roleTag: roleLabel(for: .codex),
                    nameLabel: "Codex",
                    speechSnippet: speechSnippet(for: .codex)
                )

                // Right: Soft Purple Round Orb (Gemini)
                AgentBlobMascotView(
                    brand: .gemini,
                    mood: mood(for: .gemini),
                    gazeX: gazeX(for: .gemini),
                    size: baseSize * 0.96,
                    roleTag: roleLabel(for: .gemini),
                    nameLabel: "Gemini",
                    speechSnippet: speechSnippet(for: .gemini)
                )
            }
            .padding(.horizontal, 20)

            // Compact Control & Live Status Pill under the Trio
            HStack(spacing: 8) {
                // Mode indicator
                HStack(spacing: 5) {
                    Image(systemName: state.collabConfig.mode.icon)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(DeskTheme.blue)
                    Text(state.collabConfig.mode.title)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DeskTheme.textPrimary)
                }

                if state.isStreaming && !state.collabPhaseLabel.isEmpty {
                    Text("·")
                        .foregroundStyle(DeskTheme.textTertiary)
                    HStack(spacing: 5) {
                        ProgressView().controlSize(.mini).scaleEffect(0.55)
                        Text(state.collabPhaseLabel)
                            .font(.system(size: 10.8, weight: .medium))
                            .foregroundStyle(DeskTheme.amber)
                            .lineLimit(1)
                    }
                } else {
                    Text("·")
                        .foregroundStyle(DeskTheme.textTertiary)

                    Button {
                        state.swapCollabRoles()
                    } label: {
                        Label("互换角色", systemImage: "arrow.left.arrow.right")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(DeskTheme.blue)
                    }
                    .buttonStyle(.plain)
                    .disabled(state.isStreaming)

                    Text("·")
                        .foregroundStyle(DeskTheme.textTertiary)

                    Button("调整组合") {
                        state.showCollabPopover = true
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(DeskTheme.textSecondary)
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

                            Text(showInternalDiscussion || isLatestActive ? "收起" : "查看讨论过程")
                                .font(.system(size: 10.5))
                                .foregroundStyle(DeskTheme.textTertiary)
                            Image(systemName: (showInternalDiscussion || isLatestActive) ? "chevron.down" : "chevron.right")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(DeskTheme.textTertiary)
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
                    BrandLogoView(brand: directorBrand, size: 12)
                    Text("×")
                        .font(.system(size: 9.5))
                        .foregroundStyle(DeskTheme.textTertiary)
                    BrandLogoView(brand: workerBrand, size: 12)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(Color.white.opacity(0.05)))

                Spacer()

                if !episode.allChangedFiles.isEmpty {
                    Button {
                        onOpenDiff(nil)
                    } label: {
                        Label("查看改动 Diff (\(episode.allChangedFiles.count))", systemImage: "arrow.triangle.branch")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(DeskTheme.blue)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(RoundedRectangle(cornerRadius: 6).fill(DeskTheme.blue.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                }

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
                    Label(copiedResult ? "已复制" : "复制结果", systemImage: copiedResult ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(copiedResult ? DeskTheme.green : DeskTheme.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.05)))
                }
                .buttonStyle(.plain)
            }

            Rectangle().fill(DeskTheme.hairline).frame(height: 0.7)

            // Crisp Final Markdown Body
            MarkdownContentView(
                text: cleanedBody,
                isStreaming: false,
                accentColor: DeskTheme.green
            )

            // Consolidated Changed Files Strip (if any edits happened during the huddle)
            if !episode.allChangedFiles.isEmpty {
                Rectangle().fill(DeskTheme.hairline).frame(height: 0.6)
                VStack(alignment: .leading, spacing: 5) {
                    Text("本轮协同修改的文件 (\(episode.allChangedFiles.count))")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DeskTheme.textSecondary)

                    WrapFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                        ForEach(episode.allChangedFiles) { file in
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
                                        .fill(Color.white.opacity(0.05))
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
                            isStreaming: step.isStreaming,
                            accentColor: msgBrand.accentColor
                        )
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
                    .foregroundStyle(opt.isAllow ? Color.black.opacity(0.9) : DeskTheme.textPrimary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(opt.isAllow ? DeskTheme.textPrimary : Color.white.opacity(0.08))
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
