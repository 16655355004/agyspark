import AppKit
import SwiftUI

/// Equatable Markdown renderer backed by bounded `RenderCache` (blocks + syntax highlight).
struct MarkdownContentView: View, Equatable {
    let text: String
    let isStreaming: Bool
    let accentColor: Color

    nonisolated static func == (lhs: MarkdownContentView, rhs: MarkdownContentView) -> Bool {
        lhs.text == rhs.text && lhs.isStreaming == rhs.isStreaming
    }

    var body: some View {
        let blocks = MarkdownParser.parse(text, cacheable: !isStreaming)
        VStack(alignment: .leading, spacing: 10) {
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
            Text(MarkdownParser.inlineAttributed(content))
                .font(headingFont(for: level))
                .foregroundStyle(DeskTheme.textPrimary)
                .padding(.top, level <= 2 ? 6 : 2)

        case .paragraph(let content):
            Text(MarkdownParser.inlineAttributed(content))
                .font(.system(size: 13.5, weight: .regular))
                .lineSpacing(4.5)
                .foregroundStyle(DeskTheme.textPrimary)

        case .code(let language, let code, _):
            CodeBlockView(language: language, code: code, accentColor: accentColor)

        case .quote(let content):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(accentColor.opacity(0.65))
                    .frame(width: 3)
                Text(MarkdownParser.inlineAttributed(content))
                    .font(.system(size: 13, weight: .regular))
                    .lineSpacing(4)
                    .foregroundStyle(DeskTheme.textSecondary)
            }
            .padding(.vertical, 2)

        case .list(let ordered, let items):
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(ordered ? "\(idx + 1)." : "•")
                            .font(.system(size: 12.5, weight: .semibold, design: ordered ? .monospaced : .default))
                            .foregroundStyle(accentColor.opacity(0.85))
                            .frame(minWidth: ordered ? 18 : 10, alignment: .trailing)
                        Text(MarkdownParser.inlineAttributed(item))
                            .font(.system(size: 13.5))
                            .lineSpacing(4)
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
                .frame(height: 1)
                .padding(.vertical, 4)
        }
    }

    private func headingFont(for level: Int) -> Font {
        switch level {
        case 1: return .system(size: 19, weight: .bold)
        case 2: return .system(size: 16.5, weight: .semibold)
        case 3: return .system(size: 14.5, weight: .semibold)
        default: return .system(size: 13.5, weight: .semibold)
        }
    }
}

private struct CodeBlockView: View {
    let language: String
    let code: String
    let accentColor: Color

    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(language.isEmpty ? "text" : language.lowercased())
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(DeskTheme.textSecondary)
                Spacer()
                Button {
                    copyCode()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10.5, weight: .medium))
                        Text(copied ? "已复制" : "复制")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(copied ? DeskTheme.green : DeskTheme.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(Color.white.opacity(copied ? 0.10 : 0.05))
                    )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.white.opacity(0.035))

            Rectangle()
                .fill(DeskTheme.hairline)
                .frame(height: 0.7)

            ScrollView(.horizontal, showsIndicators: true) {
                Text(SyntaxHighlighter.highlight(code: code, language: language))
                    .font(.system(size: 12.2, weight: .regular, design: .monospaced))
                    .lineSpacing(3.5)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(DeskTheme.codeBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(DeskTheme.specularStroke(topOpacity: 0.14, bottomOpacity: 0.05), lineWidth: 0.75)
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func copyCode() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(code, forType: .string)
        copied = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.4))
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
                .background(Color.white.opacity(0.06))

                ForEach(Array(rows.enumerated()), id: \.offset) { rowIdx, row in
                    GridRow {
                        ForEach(0..<max(headers.count, row.count), id: \.self) { colIdx in
                            let cell = colIdx < row.count ? row[colIdx] : ""
                            Text(MarkdownParser.inlineAttributed(cell))
                                .font(.system(size: 12))
                                .foregroundStyle(DeskTheme.textSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .background(rowIdx % 2 == 1 ? Color.white.opacity(0.025) : Color.clear)
                }
            }
            .background(DeskTheme.codeBackground.opacity(0.75))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(DeskTheme.hairline, lineWidth: 0.75)
            )
        }
    }
}
