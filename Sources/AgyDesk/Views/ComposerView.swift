import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Curated Slash Commands (最常用快捷命令)

private struct SlashCommandItem: Identifiable, Equatable {
    let id: String
    let command: String
    let title: String
    let subtitle: String
    let icon: String
    let shortcutHint: String
}

struct ComposerView: View {
    @ObservedObject var state: AppState
    @State private var isDropTargeted = false
    @State private var editorHeight: CGFloat = 44
    @State private var selectedSlashIndex: Int = 0
    @State private var slashPaletteDismissed: Bool = false

    private let builtInCommands: [SlashCommandItem] = [
        SlashCommandItem(
            id: "new",
            command: "/new",
            title: "新建对话",
            subtitle: "开始一段全新的空白会话",
            icon: "plus.bubble.fill",
            shortcutHint: "⌘N"
        ),
        SlashCommandItem(
            id: "model",
            command: "/model",
            title: "切换模型",
            subtitle: "在 Gemini / Claude 可用模型间快速切换",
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
            subtitle: "开启或关闭 --sandbox 终端安全沙箱",
            icon: "checkmark.shield.fill",
            shortcutHint: "安全"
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
        if q.isEmpty { return builtInCommands }
        return builtInCommands.filter {
            $0.command.lowercased().contains(q)
                || $0.title.localizedCaseInsensitiveContains(q)
                || $0.subtitle.localizedCaseInsensitiveContains(q)
        }
    }

    private var isSlashPaletteVisible: Bool {
        state.connectionState == .ready && !filteredCommands.isEmpty
    }

    var body: some View {
        VStack(spacing: 8) {
            // Floating Slash Command Palette (输入 / 或按 ⌘/ 唤起)
            if isSlashPaletteVisible {
                slashPaletteView
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            // Attachment preview chips
            if !state.attachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(state.attachments) { att in
                            ComposerAttachmentChip(attachment: att) {
                                state.removeAttachment(att.id)
                            }
                        }
                    }
                    .padding(.horizontal, 2)
                }
            }

            // Main Dark-Glass Composer Box
            VStack(spacing: 6) {
                NativeIMESafeTextView(
                    text: $state.draftText,
                    dynamicHeight: $editorHeight,
                    focusTrigger: state.focusSlashTrigger,
                    placeholder: "输入问题，或输入 / 唤起快捷命令…（Enter 发送，Shift+Enter 换行）",
                    isDisabled: state.connectionState != .ready,
                    accentColor: NSColor(state.currentBrand.accentColor),
                    onSubmit: {
                        if isSlashPaletteVisible {
                            executeSelectedSlashCommand()
                        } else if handleExactSlashIfTyped() {
                            return
                        } else {
                            state.sendCurrentDraft()
                        }
                    },
                    onArrowUp: {
                        guard isSlashPaletteVisible else { return false }
                        let count = filteredCommands.count
                        selectedSlashIndex = (selectedSlashIndex - 1 + count) % count
                        return true
                    },
                    onArrowDown: {
                        guard isSlashPaletteVisible else { return false }
                        let count = filteredCommands.count
                        selectedSlashIndex = (selectedSlashIndex + 1) % count
                        return true
                    },
                    onTab: {
                        guard isSlashPaletteVisible else { return false }
                        executeSelectedSlashCommand()
                        return true
                    },
                    onEscape: {
                        guard isSlashPaletteVisible else { return false }
                        slashPaletteDismissed = true
                        return true
                    },
                    onPasteImage: { image in
                        state.attachPastedImage(image)
                    }
                )
                .frame(height: min(max(editorHeight, 44), 180))

                HStack(spacing: 8) {
                    Button {
                        state.pickAttachments()
                    } label: {
                        Image(systemName: "paperclip")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(DeskTheme.textSecondary)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Color.white.opacity(0.06)))
                    }
                    .buttonStyle(.plain)
                    .disabled(state.connectionState != .ready)
                    .help("添加文件或图片附件")

                    Button {
                        slashPaletteDismissed = false
                        state.triggerSlashCommandPalette()
                    } label: {
                        Text("/")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(isSlashPaletteVisible ? state.currentBrand.accentColor : DeskTheme.textSecondary)
                            .frame(width: 28, height: 28)
                            .background(
                                Circle()
                                    .fill(isSlashPaletteVisible ? state.currentBrand.accentColor.opacity(0.18) : Color.white.opacity(0.06))
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(state.connectionState != .ready)
                    .help("快捷命令 (输入 / 或 ⌘/)")

                    if !state.liveStatusText.isEmpty {
                        HStack(spacing: 5) {
                            if state.isStreaming {
                                ProgressView()
                                    .controlSize(.mini)
                                    .scaleEffect(0.65)
                            }
                            Text(state.liveStatusText)
                                .font(.system(size: 11))
                                .foregroundStyle(DeskTheme.textTertiary)
                                .lineLimit(1)
                        }
                    }

                    Spacer()

                    if state.isStreaming {
                        Button {
                            state.stopGeneration()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "stop.fill")
                                    .font(.system(size: 10))
                                Text("停止")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(DeskTheme.red.opacity(0.88))
                            )
                        }
                        .buttonStyle(.plain)
                        .help("停止生成 (Esc)")
                    } else {
                        let canSend = state.connectionState == .ready
                            && (!state.draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !state.attachments.isEmpty)
                        Button {
                            if isSlashPaletteVisible {
                                executeSelectedSlashCommand()
                            } else if !handleExactSlashIfTyped() {
                                state.sendCurrentDraft()
                            }
                        } label: {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(canSend ? Color.black.opacity(0.9) : DeskTheme.textTertiary)
                                .frame(width: 30, height: 30)
                                .background(
                                    Circle()
                                        .fill(canSend ? state.currentBrand.accentColor : Color.white.opacity(0.08))
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSend)
                        .help("发送消息 (Enter)")
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 9)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(DeskTheme.elevatedSurface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(
                                isDropTargeted
                                    ? DeskTheme.specularStroke(tint: state.currentBrand.accentColor, topOpacity: 0.85, bottomOpacity: 0.45)
                                    : DeskTheme.specularStroke(topOpacity: 0.16, bottomOpacity: 0.05),
                                lineWidth: isDropTargeted ? 1.5 : 0.85
                            )
                    )
            )
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                handleDrop(providers: providers)
            }
        }
        .frame(maxWidth: 840)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 28)
        .padding(.bottom, 16)
        .padding(.top, 4)
        .onChange(of: state.draftText) { _, newValue in
            selectedSlashIndex = 0
            if !newValue.hasPrefix("/") {
                slashPaletteDismissed = false
            }
        }
        .animation(.easeOut(duration: 0.14), value: isSlashPaletteVisible)
    }

    private var slashPaletteView: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("快捷命令")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(DeskTheme.textTertiary)
                Spacer()
                Text("↑↓ 选择 · Enter / Tab 执行 · Esc 关闭")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(DeskTheme.textTertiary)
            }
            .padding(.horizontal, 10)
            .padding(.top, 4)
            .padding(.bottom, 2)

            ForEach(Array(filteredCommands.enumerated()), id: \.element.id) { idx, cmd in
                let isSelected = idx == min(selectedSlashIndex, max(0, filteredCommands.count - 1))
                Button {
                    executeSlashCommand(cmd)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: cmd.icon)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(isSelected ? state.currentBrand.accentColor : DeskTheme.textSecondary)
                            .frame(width: 18)

                        Text(cmd.command)
                            .font(.system(size: 12.2, weight: .bold, design: .monospaced))
                            .foregroundStyle(isSelected ? state.currentBrand.accentColor : DeskTheme.textPrimary)
                            .frame(width: 78, alignment: .leading)

                        Text(cmd.title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DeskTheme.textPrimary)

                        Text(cmd.subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(DeskTheme.textTertiary)
                            .lineLimit(1)

                        Spacer()

                        Text(cmd.shortcutHint)
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(DeskTheme.textTertiary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.white.opacity(0.06)))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isSelected ? state.currentBrand.accentColor.opacity(0.16) : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    if hovering {
                        selectedSlashIndex = idx
                    }
                }
            }
        }
        .padding(7)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(DeskTheme.popoverSurface.opacity(0.98))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(
                            DeskTheme.specularStroke(tint: state.currentBrand.accentColor, topOpacity: 0.36, bottomOpacity: 0.10),
                            lineWidth: 0.8
                        )
                )
                .shadow(color: Color.black.opacity(0.42), radius: 18, y: 6)
        )
    }

    private func executeSelectedSlashCommand() {
        guard !filteredCommands.isEmpty else { return }
        let idx = min(max(0, selectedSlashIndex), filteredCommands.count - 1)
        executeSlashCommand(filteredCommands[idx])
    }

    private func handleExactSlashIfTyped() -> Bool {
        let trimmed = state.draftText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let match = builtInCommands.first(where: { $0.command == trimmed }) {
            executeSlashCommand(match)
            return true
        }
        return false
    }

    private func executeSlashCommand(_ cmd: SlashCommandItem) {
        state.draftText = ""
        slashPaletteDismissed = false
        selectedSlashIndex = 0

        switch cmd.id {
        case "new":
            state.startNewConversation()
        case "model":
            state.cycleModel()
        case "plan":
            state.togglePlanMode()
        case "effort":
            state.cycleEffort()
        case "usage":
            state.refreshUsageInBackground()
            state.showUsagePopover = true
        case "sandbox":
            state.toggleSandbox(!state.sandboxEnabled)
        case "notch":
            state.toggleNotchIslandSync()
        default:
            break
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
                        .frame(width: 24, height: 24)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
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
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(DeskTheme.textPrimary)
                .lineLimit(1)
                .frame(maxWidth: 160, alignment: .leading)

            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(DeskTheme.textTertiary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .deskGlassCard(cornerRadius: 9)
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
        tv.font = NSFont.systemFont(ofSize: 13.5, weight: .regular)
        tv.textColor = NSColor.white.withAlphaComponent(0.94)
        tv.insertionPointColor = accentColor
        tv.selectedTextAttributes = [
            .backgroundColor: accentColor.withAlphaComponent(0.32),
            .foregroundColor: NSColor.white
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
        tv.placeholderString = placeholder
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
            let target = max(44, min(180, ceil(usedRect.height + tv.textContainerInset.height * 2 + 6)))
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
            case 36, 76: // Return / Keypad Enter
                if !event.modifierFlags.contains(.shift) {
                    onSubmit?()
                    return
                }
            case 126: // Up arrow
                if onArrowUp?() == true { return }
            case 125: // Down arrow
                if onArrowDown?() == true { return }
            case 48: // Tab
                if onTab?() == true { return }
            case 53: // Escape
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
                .font: font ?? NSFont.systemFont(ofSize: 13.5),
                .foregroundColor: NSColor.white.withAlphaComponent(0.32)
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
