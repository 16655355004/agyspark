import AppKit
import SwiftUI

/// Equatable Markdown renderer backed by bounded `RenderCache`, styled for Antigravity's
/// clean editorial reading scale and matte-graphite code surfaces.
struct MarkdownContentView: View, Equatable {
    let text: String
    let isStreaming: Bool
    @Environment(\.colorScheme) private var colorScheme

    nonisolated static func == (lhs: MarkdownContentView, rhs: MarkdownContentView) -> Bool {
        lhs.text == rhs.text && lhs.isStreaming == rhs.isStreaming
    }

    var body: some View {
        let blocks = MarkdownParser.parse(text, cacheable: !isStreaming)
        VStack(alignment: .leading, spacing: 11) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                blockView(block)
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let content):
            Text(MarkdownParser.inlineAttributed(content, cacheable: !isStreaming))
                .font(headingFont(for: level))
                .tracking(level <= 2 ? -0.25 : 0)
                .foregroundStyle(DeskTheme.textPrimary)
                .padding(.top, level <= 2 ? 7 : 3)

        case .paragraph(let content):
            Text(MarkdownParser.inlineAttributed(content, cacheable: !isStreaming))
                .font(.system(size: 14, weight: .regular))
                .lineSpacing(5)
                .foregroundStyle(DeskTheme.textPrimary)

        case .code(let language, let code):
            CodeBlockView(language: language, code: code, isDark: colorScheme == .dark, isStreaming: isStreaming)

        case .quote(let content):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 1)
                    .fill(DeskTheme.borderStrong)
                    .frame(width: 2.5)
                Text(MarkdownParser.inlineAttributed(content, cacheable: !isStreaming))
                    .font(.system(size: 13.5, weight: .regular))
                    .lineSpacing(4.5)
                    .foregroundStyle(DeskTheme.textSecondary)
            }
            .padding(.vertical, 2)

        case .list(let ordered, let items):
            VStack(alignment: .leading, spacing: 5.5) {
                ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(ordered ? "\(idx + 1)." : "•")
                            .font(.system(size: 13, weight: .medium, design: ordered ? .monospaced : .default))
                            .foregroundStyle(DeskTheme.textSecondary)
                            .frame(minWidth: ordered ? 18 : 10, alignment: .trailing)
                        Text(MarkdownParser.inlineAttributed(item, cacheable: !isStreaming))
                            .font(.system(size: 14))
                            .lineSpacing(4.5)
                            .foregroundStyle(DeskTheme.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }

        case .table(let headers, let rows):
            MarkdownTableView(headers: headers, rows: rows)

        case .divider:
            Rectangle()
                .fill(DeskTheme.hairline)
                .frame(height: 0.8)
                .padding(.vertical, 5)
        }
    }

    private func headingFont(for level: Int) -> Font {
        switch level {
        case 1: return .system(size: 19.5, weight: .semibold)
        case 2: return .system(size: 16.5, weight: .semibold)
        case 3: return .system(size: 14.8, weight: .semibold)
        default: return .system(size: 14, weight: .semibold)
        }
    }
}

private struct CodeBlockView: View {
    let language: String
    let code: String
    let isDark: Bool
    let isStreaming: Bool

    @State private var copied = false
    @State private var resetTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(language.isEmpty ? "text" : language.lowercased())
                    .font(.system(size: 10.8, weight: .medium, design: .monospaced))
                    .foregroundStyle(DeskTheme.textTertiary)
                Spacer()
                Button {
                    copyCode()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10, weight: .medium))
                        Text(copied ? "已复制" : "复制")
                            .font(.system(size: 10.8, weight: .medium))
                    }
                    .foregroundStyle(copied ? DeskTheme.green : DeskTheme.textSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(copied ? DeskTheme.green.opacity(0.12) : DeskTheme.pillFill)
                    )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6.5)
            .background(DeskTheme.elevatedSurface.opacity(0.65))

            Rectangle()
                .fill(DeskTheme.hairline)
                .frame(height: 0.7)

            ScrollView(.horizontal, showsIndicators: true) {
                Text(SyntaxHighlighter.highlight(code: code, language: language, isDark: isDark, cacheable: !isStreaming))
                    .font(.system(size: 12.4, weight: .regular, design: .monospaced))
                    .lineSpacing(4)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(DeskTheme.codeBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(DeskTheme.borderSubtle, lineWidth: 0.8)
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func copyCode() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(code, forType: .string)
        copied = true
        resetTask?.cancel()
        resetTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.4))
            guard !Task.isCancelled else { return }
            copied = false
        }
    }
}

private struct MarkdownTableView: View {
    let headers: [String]
    let rows: [[String]]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: true) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(Array(headers.enumerated()), id: \.offset) { _, header in
                        Text(MarkdownParser.inlineAttributed(header))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DeskTheme.textPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .background(DeskTheme.elevatedSurface)

                ForEach(Array(rows.enumerated()), id: \.offset) { rowIdx, row in
                    GridRow {
                        ForEach(0..<max(headers.count, row.count), id: \.self) { colIdx in
                            let cell = colIdx < row.count ? row[colIdx] : ""
                            Text(MarkdownParser.inlineAttributed(cell))
                                .font(.system(size: 12.2))
                                .foregroundStyle(DeskTheme.textSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6.5)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .background(rowIdx % 2 == 1 ? DeskTheme.subtleFill : Color.clear)
                }
            }
            .background(DeskTheme.codeBackground)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(DeskTheme.hairline, lineWidth: 0.8)
            )
        }
    }
}
