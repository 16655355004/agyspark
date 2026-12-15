import AppKit
import Foundation
import SwiftUI

enum MarkdownBlock: Equatable, Sendable {
    case heading(level: Int, text: String)
    case paragraph(text: String)
    case code(language: String, code: String)
    case quote(text: String)
    case list(ordered: Bool, items: [String])
    case table(headers: [String], rows: [[String]])
    case divider
}

/// Fast, zero-dependency block-level Markdown parser + lightweight syntax highlighter.
/// Safe for streaming partial tokens (e.g. unclosed fenced code blocks) and cached via `RenderCache`.
enum MarkdownParser {
    static func parse(_ source: String, cacheable: Bool) -> [MarkdownBlock] {
        guard cacheable else {
            return parseUncached(source)
        }
        let key = cacheKey(for: source)
        if let cached = RenderCache.shared.cachedBlocks(for: key) {
            return cached
        }

        let blocks = parseUncached(source)
        RenderCache.shared.storeBlocks(blocks, for: key, cost: source.utf8.count)
        return blocks
    }

    private static func cacheKey(for text: String) -> String {
        var hash: UInt64 = 14695981039346656037
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return "\(text.utf8.count)-\(hash)"
    }

    private static func parseUncached(_ source: String) -> [MarkdownBlock] {
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var blocks: [MarkdownBlock] = []
        var i = 0
        let count = lines.count

        while i < count {
            let rawLine = lines[i]
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                i += 1
                continue
            }

            // 1. Fenced code block (supports unclosed fence while streaming)
            if trimmed.hasPrefix("```") {
                let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var codeLines: [String] = []
                i += 1
                while i < count {
                    let candidate = lines[i].trimmingCharacters(in: .whitespaces)
                    if candidate.hasPrefix("```") {
                        i += 1
                        break
                    }
                    codeLines.append(lines[i])
                    i += 1
                }
                blocks.append(.code(language: lang, code: codeLines.joined(separator: "\n")))
                continue
            }

            // 2. Horizontal rule
            if isDivider(trimmed) {
                blocks.append(.divider)
                i += 1
                continue
            }

            // 3. Heading
            if let (level, headingText) = parseHeading(trimmed) {
                blocks.append(.heading(level: level, text: headingText))
                i += 1
                continue
            }

            // 4. Table (header + separator row)
            if trimmed.contains("|"), i + 1 < count, isTableSeparator(lines[i + 1]) {
                let headers = splitTableRow(rawLine)
                i += 2
                var rows: [[String]] = []
                while i < count {
                    let rowTrimmed = lines[i].trimmingCharacters(in: .whitespaces)
                    if rowTrimmed.isEmpty || !rowTrimmed.contains("|") {
                        break
                    }
                    rows.append(splitTableRow(lines[i]))
                    i += 1
                }
                blocks.append(.table(headers: headers, rows: rows))
                continue
            }

            // 5. Blockquote
            if trimmed.hasPrefix(">") {
                var quoteLines: [String] = []
                while i < count {
                    let t = lines[i].trimmingCharacters(in: .whitespaces)
                    if t.hasPrefix(">") {
                        let stripped = String(t.dropFirst()).trimmingCharacters(in: .whitespaces)
                        quoteLines.append(stripped)
                        i += 1
                    } else {
                        break
                    }
                }
                blocks.append(.quote(text: quoteLines.joined(separator: "\n")))
                continue
            }

            // 6. Unordered / Ordered list
            if let (ordered, firstItem) = parseListItem(trimmed) {
                var items: [String] = [firstItem]
                i += 1
                while i < count {
                    let t = lines[i].trimmingCharacters(in: .whitespaces)
                    if let (nextOrdered, nextItem) = parseListItem(t), nextOrdered == ordered {
                        items.append(nextItem)
                        i += 1
                    } else {
                        break
                    }
                }
                blocks.append(.list(ordered: ordered, items: items))
                continue
            }

            // 7. Paragraph
            var paraLines: [String] = [rawLine]
            i += 1
            while i < count {
                let nextRaw = lines[i]
                let nextTrimmed = nextRaw.trimmingCharacters(in: .whitespaces)
                if nextTrimmed.isEmpty
                    || nextTrimmed.hasPrefix("```")
                    || nextTrimmed.hasPrefix(">")
                    || isDivider(nextTrimmed)
                    || parseHeading(nextTrimmed) != nil
                    || parseListItem(nextTrimmed) != nil
                    || (nextTrimmed.contains("|") && i + 1 < count && isTableSeparator(lines[i + 1])) {
                    break
                }
                paraLines.append(nextRaw)
                i += 1
            }
            blocks.append(.paragraph(text: paraLines.joined(separator: "\n")))
        }

        return blocks
    }

    private static func isDivider(_ line: String) -> Bool {
        guard line.count >= 3 else { return false }
        let stripped = line.replacingOccurrences(of: " ", with: "")
        guard stripped.count >= 3 else { return false }
        return stripped.allSatisfy({ $0 == "-" })
            || stripped.allSatisfy({ $0 == "*" })
            || stripped.allSatisfy({ $0 == "_" })
    }

    private static func parseHeading(_ line: String) -> (Int, String)? {
        var level = 0
        for ch in line {
            if ch == "#" { level += 1 } else { break }
        }
        guard level >= 1 && level <= 6 else { return nil }
        let rest = line.dropFirst(level)
        guard rest.first == " " else { return nil }
        return (level, String(rest.dropFirst()).trimmingCharacters(in: .whitespaces))
    }

    private static func parseListItem(_ line: String) -> (Bool, String)? {
        if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
            return (false, String(line.dropFirst(2)))
        }
        if let dotIdx = line.firstIndex(of: "."), dotIdx > line.startIndex {
            let prefix = line[line.startIndex..<dotIdx]
            let afterDot = line.index(after: dotIdx)
            if prefix.allSatisfy(\.isNumber),
               afterDot < line.endIndex,
               line[afterDot] == " " {
                let contentStart = line.index(after: afterDot)
                return (true, String(line[contentStart...]))
            }
        }
        return nil
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|"), trimmed.contains("-") else { return false }
        let allowed = CharacterSet(charactersIn: "|:- ")
        return trimmed.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    private static func splitTableRow(_ line: String) -> [String] {
        var trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("|") { trimmed.removeFirst() }
        if trimmed.hasSuffix("|") { trimmed.removeLast() }
        return trimmed.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    static func inlineAttributed(_ text: String, cacheable: Bool = true) -> AttributedString {
        let key = cacheable ? cacheKey(for: text) : ""
        if cacheable, let cached = RenderCache.shared.cachedInline(for: key) {
            return cached
        }

        let options = AttributedString.MarkdownParsingOptions(
            allowsExtendedAttributes: false,
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        let result: AttributedString
        if var parsed = try? AttributedString(markdown: text, options: options) {
            for run in parsed.runs {
                if let intent = run.inlinePresentationIntent, intent.contains(.code) {
                    parsed[run.range].font = .system(size: 12.6, weight: .regular, design: .monospaced)
                    parsed[run.range].foregroundColor = DeskTheme.textPrimary
                    parsed[run.range].backgroundColor = DeskTheme.pillFill
                }
                if run.link != nil {
                    parsed[run.range].foregroundColor = DeskTheme.blue
                }
            }
            result = parsed
        } else {
            result = AttributedString(text)
        }

        if cacheable {
            RenderCache.shared.storeInline(result, for: key, cost: text.utf8.count)
        }
        return result
    }
}

// MARK: - Lightweight Adaptive Native Syntax Highlighter

enum SyntaxHighlighter {
    private static let stringRegex = try! NSRegularExpression(pattern: #""(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'"#)
    private static let lineCommentRegex = try! NSRegularExpression(pattern: #"(?m)(//.*$|#.*$)"#)
    private static let numberRegex = try! NSRegularExpression(pattern: #"\b\d+(?:\.\d+)?\b"#)
    private static let typeRegex = try! NSRegularExpression(pattern: #"\b[A-Z][A-Za-z0-9_]*\b"#)
    private static let keywordRegex = try! NSRegularExpression(
        pattern: #"\b(?:func|let|var|struct|class|enum|actor|protocol|extension|import|return|if|else|guard|switch|case|default|for|while|in|try|catch|throw|throws|async|await|public|private|internal|static|final|override|init|deinit|self|Self|nil|true|false|def|from|as|with|yield|lambda|None|True|False|const|function|export|interface|type|new|this|null|undefined|fn|pub|mut|impl|match|use|mod|package|go|defer|chan|select|SELECT|FROM|WHERE|INSERT|UPDATE|DELETE|JOIN|ORDER|BY|GROUP|LIMIT|echo|fi|then|elif|done|esac)\b"#
    )

    static func highlight(code: String, language: String, isDark: Bool, cacheable: Bool = true) -> AttributedString {
        let cacheKey = cacheable ? "\(isDark ? "d" : "l")|\(language.lowercased())|\(code.utf8.count)|\(code.hashValue)" : ""
        if cacheable, let cached = RenderCache.shared.cachedCode(for: cacheKey) {
            return cached
        }

        // Guard against enormous generated blobs so highlighting stays sub-millisecond
        if code.utf8.count > 24_000 {
            var plain = AttributedString(code)
            plain.foregroundColor = DeskTheme.textPrimary
            return plain
        }

        let baseColor = isDark
            ? NSColor(calibratedWhite: 0.90, alpha: 1.0)
            : NSColor(calibratedRed: 0.14, green: 0.16, blue: 0.20, alpha: 1.0)
        let typeColor = isDark
            ? NSColor(calibratedRed: 0.45, green: 0.82, blue: 0.98, alpha: 1.0)
            : NSColor(calibratedRed: 0.04, green: 0.42, blue: 0.64, alpha: 1.0)
        let keywordColor = isDark
            ? NSColor(calibratedRed: 0.78, green: 0.56, blue: 1.00, alpha: 1.0)
            : NSColor(calibratedRed: 0.56, green: 0.14, blue: 0.68, alpha: 1.0)
        let numberColor = isDark
            ? NSColor(calibratedRed: 0.98, green: 0.72, blue: 0.40, alpha: 1.0)
            : NSColor(calibratedRed: 0.76, green: 0.34, blue: 0.04, alpha: 1.0)
        let stringColor = isDark
            ? NSColor(calibratedRed: 0.54, green: 0.88, blue: 0.62, alpha: 1.0)
            : NSColor(calibratedRed: 0.11, green: 0.52, blue: 0.24, alpha: 1.0)
        let commentColor = isDark
            ? NSColor(calibratedWhite: 0.52, alpha: 1.0)
            : NSColor(calibratedWhite: 0.44, alpha: 1.0)

        let nsMutable = NSMutableAttributedString(
            string: code,
            attributes: [.foregroundColor: baseColor]
        )
        let fullRange = NSRange(location: 0, length: (code as NSString).length)

        apply(typeRegex, color: typeColor, to: nsMutable, in: fullRange)
        apply(keywordRegex, color: keywordColor, to: nsMutable, in: fullRange)
        apply(numberRegex, color: numberColor, to: nsMutable, in: fullRange)

        var stringRanges: [NSRange] = []
        stringRegex.enumerateMatches(in: code, options: [], range: fullRange) { match, _, _ in
            guard let r = match?.range, r.length > 0 else { return }
            stringRanges.append(r)
            nsMutable.addAttribute(.foregroundColor, value: stringColor, range: r)
        }

        // Skip comment matches that start inside a string literal (e.g. "https://..." or "#FF6B1A")
        lineCommentRegex.enumerateMatches(in: code, options: [], range: fullRange) { match, _, _ in
            guard let r = match?.range, r.length > 0 else { return }
            let insideString = stringRanges.contains { NSLocationInRange(r.location, $0) }
            if !insideString {
                nsMutable.addAttribute(.foregroundColor, value: commentColor, range: r)
            }
        }

        let result = (try? AttributedString(nsMutable, including: \.appKit)) ?? AttributedString(code)
        if cacheable {
            RenderCache.shared.storeCode(result, for: cacheKey, cost: code.utf8.count * 2)
        }
        return result
    }

    private static func apply(_ regex: NSRegularExpression, color: NSColor, to target: NSMutableAttributedString, in range: NSRange) {
        regex.enumerateMatches(in: target.string, options: [], range: range) { match, _, _ in
            guard let r = match?.range, r.length > 0 else { return }
            target.addAttribute(.foregroundColor, value: color, range: r)
        }
    }
}
