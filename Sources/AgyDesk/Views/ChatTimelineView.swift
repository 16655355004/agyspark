import AppKit
import SwiftUI

struct ChatTimelineView: View {
    @ObservedObject var state: AppState

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if state.messages.isEmpty && !state.isSwitchingSession {
                    WelcomeEmptyView(state: state)
                        .frame(maxWidth: 740)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 70)
                        .padding(.horizontal, 28)
                } else {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(state.messages) { msg in
                            MessageRowView(
                                message: msg,
                                brand: state.currentBrand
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
                            .frame(height: 12)
                            .id("timeline-bottom")
                    }
                    .frame(maxWidth: 840)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 20)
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

// MARK: - Empty Welcome State

private struct WelcomeEmptyView: View {
    @ObservedObject var state: AppState

    private let starters: [(icon: String, title: String, prompt: String)] = [
        ("folder.badge.questionmark", "梳理当前项目结构", "帮我快速梳理当前工作区目录结构、核心入口文件与构建方式。"),
        ("wrench.and.screwdriver", "检查潜在代码问题", "扫描当前项目最近改动的代码，指出潜在的性能瓶颈或并发风险。"),
        ("doc.text.magnifyingglass", "解释构建与依赖配置", "读取当前项目的配置文件，用简明列表说明技术栈与编译打包流程。")
    ]

    var body: some View {
        VStack(spacing: 22) {
            ZStack {
                Circle()
                    .fill(state.currentBrand.accentColor.opacity(0.16))
                    .frame(width: 72, height: 72)
                    .blur(radius: 14)
                BrandLogoView(brand: state.currentBrand, size: 42)
            }

            VStack(spacing: 7) {
                AGYSparkWordmark(brand: state.currentBrand, fontSize: 32, showSparkleAccent: true)
                Text("当前工作区：\(state.workingDirectory.path)")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(DeskTheme.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            HStack(spacing: 10) {
                ForEach(starters, id: \.title) { item in
                    Button {
                        state.draftText = item.prompt
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Image(systemName: item.icon)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(state.currentBrand.accentColor)
                            Text(item.title)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(DeskTheme.textPrimary)
                            Text(item.prompt)
                                .font(.system(size: 11))
                                .foregroundStyle(DeskTheme.textTertiary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .deskGlassCard(cornerRadius: 11)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 4)

            HStack(spacing: 14) {
                Label("Enter 发送 / Shift+Enter 换行", systemImage: "return")
                Label("输入 / 唤起快捷命令", systemImage: "command")
                Label("拖入文件或图片直接提问", systemImage: "photo.on.rectangle.angled")
            }
            .font(.system(size: 11))
            .foregroundStyle(DeskTheme.textTertiary)
        }
    }
}

// MARK: - Single Message Row

private struct MessageRowView: View {
    let message: ChatMessage
    let brand: AIBrand

    @State private var isThinkingExpanded = false

    var body: some View {
        switch message.role {
        case .user:
            userRow
        case .assistant:
            assistantRow
        case .error:
            errorRow
        case .system:
            Text(message.text)
                .font(.system(size: 12))
                .foregroundStyle(DeskTheme.textTertiary)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private var userRow: some View {
        HStack {
            Spacer(minLength: 90)
            VStack(alignment: .trailing, spacing: 6) {
                if !message.attachments.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(message.attachments) { att in
                            AttachmentPillBadge(attachment: att)
                        }
                    }
                }
                if !message.text.isEmpty {
                    Text(message.text)
                        .font(.system(size: 13.5))
                        .lineSpacing(4)
                        .foregroundStyle(DeskTheme.textPrimary)
                        .textSelection(.enabled)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(brand.accentColor.opacity(0.16))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(
                                            DeskTheme.specularStroke(tint: brand.accentColor, topOpacity: 0.36, bottomOpacity: 0.12),
                                            lineWidth: 0.75
                                        )
                                )
                        )
                }
            }
        }
    }

    private var assistantRow: some View {
        let msgBrand = message.modelName.isEmpty ? brand : AIBrand.resolve(modelName: message.modelName)

        return VStack(alignment: .leading, spacing: 10) {
            // Header
            HStack(spacing: 7) {
                BrandLogoView(brand: msgBrand, size: 15)
                Text(message.modelName.isEmpty ? msgBrand.displayName : message.modelName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DeskTheme.textSecondary)

                if message.isStreaming {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.75)
                }

                Spacer()
            }

            // 1. Collapsible Thinking Card (Collapsed by default)
            if !message.thinking.isEmpty {
                ThinkingCollapsibleCard(
                    thinking: message.thinking,
                    isActive: message.isThinkingActive,
                    duration: message.thinkingDuration,
                    accentColor: msgBrand.accentColor,
                    isExpanded: $isThinkingExpanded
                )
            }

            // 2. Compact Tool Calls Capsules
            if !message.toolCalls.isEmpty {
                ToolCallFlowView(toolCalls: message.toolCalls, accentColor: msgBrand.accentColor)
            }

            // 3. Streaming Markdown Body
            if !message.text.isEmpty {
                MarkdownContentView(
                    text: message.text,
                    isStreaming: message.isStreaming,
                    accentColor: msgBrand.accentColor
                )
            } else if message.isStreaming && message.thinking.isEmpty && message.toolCalls.isEmpty {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("正在生成…")
                        .font(.system(size: 12))
                        .foregroundStyle(DeskTheme.textTertiary)
                }
                .padding(.vertical, 4)
            }

            // 4. Auto-summarized Changed Files Card
            if !message.changedFiles.isEmpty {
                ChangedFilesCard(files: message.changedFiles)
            }

            // 5. Turn Usage Footnote
            if let usage = message.usage, usage.totalTokens > 0, !message.isStreaming {
                HStack(spacing: 8) {
                    Text("输入 \(DeskTheme.formatTokenCount(usage.inputTokens))")
                    if let pct = usage.cacheHitPercent {
                        Text("· 缓存命中 \(pct)%")
                            .foregroundStyle(DeskTheme.green.opacity(0.85))
                    }
                    Text("· 输出 \(DeskTheme.formatTokenCount(usage.outputTokens))")
                }
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(DeskTheme.textTertiary)
            }
        }
        .padding(.vertical, 4)
    }

    private var errorRow: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13))
                .foregroundStyle(DeskTheme.red)
            Text(message.text)
                .font(.system(size: 12.5))
                .foregroundStyle(DeskTheme.textPrimary)
                .textSelection(.enabled)
            Spacer()
        }
        .padding(12)
        .deskGlassCard(cornerRadius: 10, tint: DeskTheme.red, borderTint: DeskTheme.red)
    }
}

// MARK: - Collapsible Thinking Card

private struct ThinkingCollapsibleCard: View {
    let thinking: String
    let isActive: Bool
    let duration: TimeInterval?
    let accentColor: Color
    @Binding var isExpanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(DeskTheme.textTertiary)
                        .frame(width: 10)
                    Image(systemName: "brain")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(accentColor.opacity(0.9))
                    Text(headerTitle)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(DeskTheme.textSecondary)
                    if isActive {
                        ProgressView()
                            .controlSize(.mini)
                            .scaleEffect(0.7)
                    }
                    Spacer()
                    Text("\(thinking.count) 字")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(DeskTheme.textTertiary)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                Rectangle()
                    .fill(DeskTheme.hairline)
                    .frame(height: 0.6)
                ScrollView {
                    Text(thinking)
                        .font(.system(size: 12, weight: .regular))
                        .lineSpacing(3.5)
                        .foregroundStyle(DeskTheme.textSecondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(11)
                }
                .frame(maxHeight: 240)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.white.opacity(0.032))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(DeskTheme.hairline, lineWidth: 0.7)
                )
        )
    }

    private var headerTitle: String {
        if isActive {
            return "正在思考…"
        }
        if let duration {
            return String(format: "思考过程（%.1fs）", duration)
        }
        return "思考过程"
    }
}

// MARK: - Tool Call Compact Capsules (Flow Layout)

private struct ToolCallFlowView: View {
    let toolCalls: [ACPToolCallItem]
    let accentColor: Color

    var body: some View {
        WrapFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach(toolCalls) { tool in
                HStack(spacing: 5) {
                    if tool.status == .inProgress || tool.status == .pending {
                        ProgressView()
                            .controlSize(.mini)
                            .scaleEffect(0.62)
                    } else if tool.status == .failed {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(DeskTheme.red)
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(DeskTheme.green)
                    }

                    Image(systemName: tool.sfSymbolName)
                        .font(.system(size: 10))
                        .foregroundStyle(accentColor.opacity(0.9))

                    Text(tool.compactLabel)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DeskTheme.textSecondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4.5)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.048))
                        .overlay(
                            Capsule()
                                .stroke(
                                    tool.status == .inProgress ? accentColor.opacity(0.35) : DeskTheme.hairline,
                                    lineWidth: 0.7
                                )
                        )
                )
                .help(tool.title.isEmpty ? tool.name : tool.title)
            }
        }
    }
}

// MARK: - Changed Files Summary Card

private struct ChangedFilesCard: View {
    let files: [ChangedFileRecord]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "doc.on.doc.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(DeskTheme.green)
                Text("本轮改动文件 (\(files.count))")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(DeskTheme.textPrimary)
                Spacer()
            }

            ForEach(files) { file in
                HStack(spacing: 8) {
                    Text(file.isCreated ? "+" : "~")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(file.isCreated ? DeskTheme.green : DeskTheme.amber)
                        .frame(width: 12)

                    Text(file.fileName)
                        .font(.system(size: 11.8, weight: .medium))
                        .foregroundStyle(DeskTheme.textPrimary)
                        .lineLimit(1)

                    Text(file.path)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(DeskTheme.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer()

                    Button("打开") {
                        NSWorkspace.shared.open(file.url)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(DeskTheme.blue)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(DeskTheme.blue.opacity(0.12)))

                    Button("Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([file.url])
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(DeskTheme.textSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(Color.white.opacity(0.06)))
                }
                .padding(.vertical, 2)
            }
        }
        .padding(11)
        .deskGlassCard(cornerRadius: 10, tint: DeskTheme.green, borderTint: DeskTheme.green)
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
                    .font(.system(size: 13))
                    .foregroundStyle(DeskTheme.amber)
                Text("需要你的权限确认")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(DeskTheme.textPrimary)
                Spacer()
                if !request.toolName.isEmpty {
                    Text(request.toolName)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(DeskTheme.amber)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(DeskTheme.amber.opacity(0.14)))
                }
            }

            Text(request.summary)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(DeskTheme.textSecondary)
                .lineLimit(3)
                .textSelection(.enabled)

            HStack(spacing: 8) {
                Spacer()
                ForEach(request.options) { opt in
                    Button {
                        onRespond(opt)
                    } label: {
                        Text(opt.localizedTitle)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(opt.isAllow ? Color.black.opacity(0.9) : DeskTheme.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(opt.isAllow ? DeskTheme.amber : Color.white.opacity(0.08))
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(13)
        .deskGlassCard(cornerRadius: 11, tint: DeskTheme.amber, borderTint: DeskTheme.amber)
    }
}

private struct AttachmentPillBadge: View {
    let attachment: ChatAttachment

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: attachment.isImage ? "photo" : "doc")
                .font(.system(size: 10.5))
                .foregroundStyle(DeskTheme.textSecondary)
            Text(attachment.fileName)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(DeskTheme.textSecondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            Capsule()
                .fill(Color.white.opacity(0.06))
                .overlay(Capsule().stroke(DeskTheme.hairline, lineWidth: 0.7))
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
