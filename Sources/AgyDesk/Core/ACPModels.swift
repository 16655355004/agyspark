import Foundation
import SwiftUI

// MARK: - AI Brand & Visual Identity

enum AIBrand: String, CaseIterable, Sendable, Codable {
    case gemini = "logo-gemini.png"
    case claude = "logo-claude.png"
    case codex = "logo-codex.png"

    var displayName: String {
        switch self {
        case .gemini: return "Gemini"
        case .claude: return "Claude"
        case .codex: return "Codex"
        }
    }

    var accentColor: Color {
        switch self {
        case .gemini: return Color(red: 0.54, green: 0.71, blue: 0.97)   // Google Antigravity Blue #8AB4F8
        case .claude: return Color(red: 0.87, green: 0.53, blue: 0.39)   // Refined Anthropic Terracotta
        case .codex: return Color(red: 0.24, green: 0.82, blue: 0.62)    // Refined OpenAI Emerald
        }
    }

    var secondaryAccentColor: Color {
        switch self {
        case .gemini: return Color(red: 0.64, green: 0.58, blue: 0.98)
        case .claude: return Color(red: 0.94, green: 0.68, blue: 0.49)
        case .codex: return Color(red: 0.32, green: 0.70, blue: 0.94)
        }
    }

    static func resolve(modelName: String?) -> AIBrand {
        guard let raw = modelName?.lowercased(), !raw.isEmpty else {
            return .gemini
        }
        if raw.contains("codex") || raw.contains("gpt") || raw.contains("openai") || raw.hasPrefix("o1") || raw.hasPrefix("o3") || raw.hasPrefix("o4") {
            return .codex
        }
        if raw.contains("claude") || raw.contains("opus") || raw.contains("sonnet") || raw.contains("haiku") || raw.contains("anthropic") {
            return .claude
        }
        return .gemini
    }
}

// MARK: - Multi-Engine & Collaboration Models

enum AgentProvider: String, CaseIterable, Identifiable, Sendable, Codable {
    case agy
    case codex
    case claudeCode

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .agy: return "Antigravity (AGY)"
        case .codex: return "OpenAI Codex"
        case .claudeCode: return "Claude Code"
        }
    }

    var shortName: String {
        switch self {
        case .agy: return "AGY"
        case .codex: return "Codex"
        case .claudeCode: return "Claude CLI"
        }
    }

    var defaultBrand: AIBrand {
        switch self {
        case .agy: return .gemini
        case .codex: return .codex
        case .claudeCode: return .claude
        }
    }
}

enum CollabAgentChoice: String, CaseIterable, Identifiable, Sendable, Codable {
    case agyGemini
    case agyClaude
    case codex
    case claudeCode

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .agyGemini: return "Gemini (AGY)"
        case .agyClaude: return "Claude (AGY)"
        case .codex: return "Codex CLI"
        case .claudeCode: return "Claude Code CLI"
        }
    }

    var shortName: String {
        switch self {
        case .agyGemini: return "Gemini"
        case .agyClaude: return "Claude"
        case .codex: return "Codex"
        case .claudeCode: return "Claude CLI"
        }
    }

    var brand: AIBrand {
        switch self {
        case .agyGemini: return .gemini
        case .agyClaude: return .claude
        case .codex: return .codex
        case .claudeCode: return .claude
        }
    }

    var provider: AgentProvider {
        switch self {
        case .agyGemini, .agyClaude: return .agy
        case .codex: return .codex
        case .claudeCode: return .claudeCode
        }
    }
}

enum CollabWorkflowMode: String, CaseIterable, Identifiable, Sendable, Codable {
    case trioPipeline
    case trioRoundtable
    case planExecuteReview
    case executeThenReview
    case dualDebate

    var id: String { rawValue }

    var title: String {
        switch self {
        case .trioPipeline: return "铁三角流水线（三团子全员）"
        case .trioRoundtable: return "三方大乱斗会诊（三团子辩论）"
        case .planExecuteReview: return "指挥 → 执行 → 审查闭环"
        case .executeThenReview: return "直接执行 → 交叉审查"
        case .dualDebate: return "双引擎互相追问会诊"
        }
    }

    var shortTitle: String {
        switch self {
        case .trioPipeline: return "铁三角"
        case .trioRoundtable: return "三方会诊"
        case .planExecuteReview: return "指挥闭环"
        case .executeThenReview: return "交叉审查"
        case .dualDebate: return "双人会诊"
        }
    }

    var subtitle: String {
        switch self {
        case .trioPipeline:
            return "Gemini 规划架构 → Codex 编码落地（自动编译自愈）→ Claude 严苛审查并定稿"
        case .trioRoundtable:
            return "Gemini、Codex、Claude 三方轮番发表观点、互相挑刺质疑，最后汇总最佳结论"
        case .planExecuteReview:
            return "主控方规划派单 → 执行方动手改代码 → 自动提取 Git Diff 送审，未通过自动打回修复"
        case .executeThenReview:
            return "执行方直接完成任务 → 自动将改动 Diff 交给审查官验收，发现问题自动打回返工"
        case .dualDebate:
            return "两个引擎针对同一问题互相提问挑刺 → 交叉比对并融合出最优最终结论"
        }
    }

    var icon: String {
        switch self {
        case .trioPipeline: return "triangle.fill"
        case .trioRoundtable: return "person.3.fill"
        case .planExecuteReview: return "arrow.triangle.2.circlepath"
        case .executeThenReview: return "checkmark.shield"
        case .dualDebate: return "person.2.wave.2"
        }
    }

    var isTrioMode: Bool {
        self == .trioPipeline || self == .trioRoundtable
    }
}

enum ReviewStylePreset: String, CaseIterable, Identifiable, Sendable, Codable {
    case balanced
    case strict
    case securityFocused

    var id: String { rawValue }

    var title: String {
        switch self {
        case .balanced: return "平衡实用"
        case .strict: return "严格毒舌"
        case .securityFocused: return "安全并发优先"
        }
    }

    var promptDirective: String {
        switch self {
        case .balanced:
            return "请以务实高效的资深架构师标准审查：重点抓真实 Bug、逻辑缺漏与可维护性，不吹毛求疵。"
        case .strict:
            return "请以极其严苛、追求极致代码质量的首席工程师标准审查：任何边界隐患、潜在崩溃、坏味道或偷懒实现都必须毫不留情打回。"
        case .securityFocused:
            return "请重点聚焦安全漏洞、竞态/并发安全、内存泄漏、权限越界与异常恢复路径进行深度审查。"
        }
    }
}

enum AppAppearanceMode: String, CaseIterable, Identifiable, Sendable, Codable {
    case dark
    case light
    case system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dark: return "深色"
        case .light: return "浅色"
        case .system: return "跟随系统"
        }
    }

    var icon: String {
        switch self {
        case .dark: return "moon.fill"
        case .light: return "sun.max.fill"
        case .system: return "circle.lefthalf.filled"
        }
    }
}

struct VerifyRunResult: Equatable, Sendable {
    let command: String
    let exitCode: Int32
    let outputTail: String
    let durationSeconds: TimeInterval
    let ranAt: Date

    var succeeded: Bool { exitCode == 0 }
}

struct CollabConfig: Equatable, Sendable, Codable {
    var isEnabled: Bool = false
    var mode: CollabWorkflowMode = .trioPipeline
    var director: CollabAgentChoice = .agyGemini
    var worker: CollabAgentChoice = .codex
    var maxReviewRounds: Int = 2
    var autoFixOnReject: Bool = true
    var autoVerifyBuild: Bool = true
    var reviewStyle: ReviewStylePreset = .balanced

    mutating func swapRoles() {
        let prev = director
        director = worker
        worker = prev
    }

    init(
        isEnabled: Bool = false,
        mode: CollabWorkflowMode = .trioPipeline,
        director: CollabAgentChoice = .agyGemini,
        worker: CollabAgentChoice = .codex,
        maxReviewRounds: Int = 2,
        autoFixOnReject: Bool = true,
        autoVerifyBuild: Bool = true,
        reviewStyle: ReviewStylePreset = .balanced
    ) {
        self.isEnabled = isEnabled
        self.mode = mode
        self.director = director
        self.worker = worker
        self.maxReviewRounds = maxReviewRounds
        self.autoFixOnReject = autoFixOnReject
        self.autoVerifyBuild = autoVerifyBuild
        self.reviewStyle = reviewStyle
    }

    // Resilient decoding so existing saved v0.3.x CollabConfig upgrades seamlessly
    enum CodingKeys: String, CodingKey {
        case isEnabled, mode, director, worker, maxReviewRounds, autoFixOnReject, autoVerifyBuild, reviewStyle
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false
        self.mode = try c.decodeIfPresent(CollabWorkflowMode.self, forKey: .mode) ?? .trioPipeline
        self.director = try c.decodeIfPresent(CollabAgentChoice.self, forKey: .director) ?? .agyGemini
        self.worker = try c.decodeIfPresent(CollabAgentChoice.self, forKey: .worker) ?? .codex
        self.maxReviewRounds = try c.decodeIfPresent(Int.self, forKey: .maxReviewRounds) ?? 2
        self.autoFixOnReject = try c.decodeIfPresent(Bool.self, forKey: .autoFixOnReject) ?? true
        self.autoVerifyBuild = try c.decodeIfPresent(Bool.self, forKey: .autoVerifyBuild) ?? true
        self.reviewStyle = try c.decodeIfPresent(ReviewStylePreset.self, forKey: .reviewStyle) ?? .balanced
    }
}

struct AgentHandoffInfo: Equatable, Sendable {
    let fromLabel: String
    let fromBrand: AIBrand
    let toLabel: String
    let toBrand: AIBrand
    let stageTitle: String
    let detail: String
    let verdict: ReviewVerdict?
}

enum ReviewVerdict: String, Equatable, Sendable {
    case approved
    case changesRequested
    case info
}

struct ExternalCLIStatus: Equatable, Sendable {
    var binaryPath: String?
    var version: String = ""
    var isAvailable: Bool { binaryPath != nil }
}

// MARK: - Git Workspace & Checkpoint Models

struct GitFileChange: Identifiable, Equatable, Sendable {
    let path: String
    let statusCode: String // "M", "A", "D", "??", "R"
    let additions: Int
    let deletions: Int

    var id: String { path }
    var fileName: String { URL(fileURLWithPath: path).lastPathComponent }
}

struct GitWorkspaceStatus: Equatable, Sendable {
    let isGitRepo: Bool
    let branchName: String
    let changes: [GitFileChange]
    let updatedAt: Date

    static let empty = GitWorkspaceStatus(isGitRepo: false, branchName: "", changes: [], updatedAt: Date())
}

struct GitCheckpoint: Identifiable, Equatable, Sendable {
    let id: UUID
    let label: String
    let commitOrStashRef: String
    let branchName: String
    let createdAt: Date
    let changedFileCount: Int
}

struct WorkspaceFileEntry: Identifiable, Equatable, Sendable {
    let relativePath: String
    let fullPath: String
    var id: String { relativePath }
    var fileName: String { URL(fileURLWithPath: relativePath).lastPathComponent }
    var directoryHint: String {
        let dir = URL(fileURLWithPath: relativePath).deletingLastPathComponent().path
        return (dir == "." || dir.isEmpty) ? "" : dir
    }
}

// MARK: - Sendable Dynamic JSON Value

enum JSONValue: Sendable, Equatable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(any value: Any) {
        switch value {
        case is NSNull:
            self = .null
        case let b as Bool:
            self = .bool(b)
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() {
                self = .bool(n.boolValue)
            } else if n.doubleValue.rounded() == n.doubleValue && abs(n.doubleValue) < Double(Int.max) {
                self = .int(n.intValue)
            } else {
                self = .double(n.doubleValue)
            }
        case let s as String:
            self = .string(s)
        case let arr as [Any]:
            self = .array(arr.map { JSONValue(any: $0) })
        case let dict as [String: Any]:
            var out: [String: JSONValue] = [:]
            out.reserveCapacity(dict.count)
            for (k, v) in dict {
                out[k] = JSONValue(any: v)
            }
            self = .object(out)
        default:
            self = .null
        }
    }

    var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    var intValue: Int? {
        switch self {
        case .int(let i): return i
        case .double(let d): return Int(d)
        default: return nil
        }
    }

    var doubleValue: Double? {
        switch self {
        case .double(let d): return d
        case .int(let i): return Double(i)
        default: return nil
        }
    }

    var boolValue: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }

    var arrayValue: [JSONValue]? {
        if case .array(let a) = self { return a }
        return nil
    }

    var objectValue: [String: JSONValue]? {
        if case .object(let o) = self { return o }
        return nil
    }

    subscript(key: String) -> JSONValue? {
        if case .object(let dict) = self {
            return dict[key]
        }
        return nil
    }
}

// MARK: - ACP Configuration & Session Models

struct ACPConfigChoice: Identifiable, Equatable, Sendable {
    let value: String
    let name: String
    let description: String

    var id: String { value }
}

struct ACPConfigOption: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let category: String
    let currentValue: String
    let options: [ACPConfigChoice]
}

struct ACPModelEntry: Identifiable, Equatable, Sendable {
    let modelId: String
    let name: String
    var id: String { modelId }
}

struct ACPSessionSummary: Identifiable, Equatable, Sendable {
    let sessionId: String
    let cwd: String
    var title: String
    var updatedAt: Date

    var id: String { sessionId }

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "(untitled)" {
            return "未命名对话"
        }
        return trimmed
    }

    var workspaceName: String {
        let trimmed = cwd.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "/" { return "/" }
        let home = NSHomeDirectory()
        if trimmed == home { return "~" }
        return URL(fileURLWithPath: trimmed).lastPathComponent
    }
}

struct ACPAvailableCommand: Identifiable, Equatable, Sendable {
    let name: String
    let description: String
    var id: String { name }
}

struct ACPInitializeInfo: Sendable {
    let serverName: String
    let serverVersion: String
    let supportsImages: Bool
    let supportsEmbeddedContext: Bool
    let supportsLoadSession: Bool
    let supportsListSessions: Bool
}

struct ACPSessionInitResult: Sendable {
    let sessionId: String
    let configOptions: [ACPConfigOption]
    let currentModelId: String?
    let availableModels: [ACPModelEntry]
    let tierName: String?
}

struct ACPPromptResult: Sendable {
    let stopReason: String
    let usage: TurnUsage?
}

struct TurnUsage: Equatable, Sendable {
    let inputTokens: Int
    let outputTokens: Int
    let cachedReadTokens: Int
    let thoughtTokens: Int
    let totalTokens: Int

    var cacheHitPercent: Int? {
        guard inputTokens >= 500, cachedReadTokens > 0 else { return nil }
        return min(100, max(0, Int((Double(cachedReadTokens) / Double(inputTokens) * 100.0).rounded())))
    }
}

struct ContextUsage: Equatable, Sendable {
    let used: Int
    let size: Int

    var ratio: Double {
        guard size > 0 else { return 0 }
        return min(1.0, max(0.0, Double(used) / Double(size)))
    }
}

// MARK: - Tool Calls, Changed Files & Permission Requests

enum ACPToolCallStatus: String, Equatable, Sendable {
    case pending
    case inProgress = "in_progress"
    case completed
    case failed
}

struct ACPToolCallItem: Identifiable, Equatable, Sendable {
    let id: String
    var name: String
    var kind: String
    var title: String
    var status: ACPToolCallStatus
    var detail: String
    var filePaths: [String]
    var isMutatingFile: Bool
    var isCreatingFile: Bool
    let startedAt: Date
    var endedAt: Date?
    var rawArguments: String = ""
    var outputSummary: String = ""

    var compactLabel: String {
        if !detail.isEmpty {
            return "\(displayVerb) \(detail)"
        }
        if let first = filePaths.first {
            return "\(displayVerb) \(URL(fileURLWithPath: first).lastPathComponent)"
        }
        if !title.isEmpty {
            return String(title.prefix(48))
        }
        return displayVerb
    }

    var displayVerb: String {
        switch name {
        case "read_file", "view_file": return "读取"
        case "edit_file", "replace_file_content", "multi_replace_file_content", "sed_file", "notebook_edit": return "编辑"
        case "write_file", "write_to_file": return "写入"
        case "run_command": return "运行"
        case "grep_search": return "搜索"
        case "find_by_name", "list_dir": return "浏览"
        case "search_web", "read_url_content": return "检索"
        case "invoke_subagent": return "子任务"
        case "update_steps": return "规划"
        case "update_focus": return "聚焦"
        default:
            switch kind {
            case "read": return "读取"
            case "edit": return "编辑"
            case "write": return "写入"
            case "execute": return "执行"
            case "search": return "搜索"
            case "fetch": return "联网"
            case "delete": return "删除"
            case "move": return "移动"
            default: return name.isEmpty ? "工具" : name
            }
        }
    }

    var sfSymbolName: String {
        switch name {
        case "read_file", "view_file": return "doc.text"
        case "edit_file", "replace_file_content", "multi_replace_file_content", "sed_file": return "pencil.line"
        case "write_file", "write_to_file": return "doc.badge.plus"
        case "run_command": return "terminal"
        case "grep_search", "find_by_name": return "magnifyingglass"
        case "list_dir": return "folder"
        case "search_web", "read_url_content": return "globe"
        case "invoke_subagent": return "sparkles"
        default:
            switch kind {
            case "read": return "doc.text"
            case "edit", "write": return "pencil.line"
            case "execute": return "terminal"
            case "search": return "magnifyingglass"
            case "fetch": return "globe"
            case "delete": return "trash"
            default: return "wrench.and.screwdriver"
            }
        }
    }
}

struct ChangedFileRecord: Identifiable, Equatable, Sendable {
    let path: String
    var editCount: Int
    var isCreated: Bool

    var id: String { path }
    var fileName: String { URL(fileURLWithPath: path).lastPathComponent }
    var url: URL { URL(fileURLWithPath: path) }
}

struct ACPPermissionOption: Identifiable, Equatable, Sendable {
    let optionId: String
    let name: String
    let kind: String

    var id: String { optionId }

    var isAllow: Bool {
        kind.contains("allow") || optionId.lowercased().contains("allow")
    }

    var isAlways: Bool {
        kind.contains("always") || optionId.lowercased().contains("always")
    }

    var localizedTitle: String {
        switch kind {
        case "allow_once": return "仅本次允许"
        case "allow_always": return "始终允许"
        case "reject_once": return "拒绝"
        case "reject_always": return "始终拒绝"
        default: return name.isEmpty ? optionId : name
        }
    }
}

struct ACPPermissionRequest: Identifiable, Equatable, Sendable {
    let requestID: Int
    let sessionId: String
    let toolName: String
    let toolTitle: String
    let summary: String
    let options: [ACPPermissionOption]

    var id: Int { requestID }
}

// MARK: - Chat Message & Attachment Models

struct ChatAttachment: Identifiable, Equatable, Sendable {
    let id: UUID
    let url: URL
    let fileName: String
    let isImage: Bool
    let mimeType: String
    let fileSize: Int64

    init(url: URL) {
        self.id = UUID()
        self.url = url.standardizedFileURL
        self.fileName = url.lastPathComponent
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "png":
            self.isImage = true
            self.mimeType = "image/png"
        case "jpg", "jpeg":
            self.isImage = true
            self.mimeType = "image/jpeg"
        case "webp":
            self.isImage = true
            self.mimeType = "image/webp"
        case "gif":
            self.isImage = true
            self.mimeType = "image/gif"
        default:
            self.isImage = false
            self.mimeType = "application/octet-stream"
        }
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        self.fileSize = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    }
}

struct ChatMessage: Identifiable, Equatable, Sendable {
    enum Role: Equatable, Sendable {
        case user
        case assistant
        case error
        case system
        case handoff
    }

    let id: UUID
    let role: Role
    var text: String
    var thinking: String
    var thinkingStartedAt: Date?
    var thinkingDuration: TimeInterval?
    var toolCalls: [ACPToolCallItem]
    var changedFiles: [ChangedFileRecord]
    var attachments: [ChatAttachment]
    var modelName: String
    var agentRoleBadge: String?
    var brandOverride: AIBrand?
    var handoff: AgentHandoffInfo?
    var isCollabFinalResult: Bool
    let timestamp: Date
    var isStreaming: Bool
    var isThinkingActive: Bool
    var usage: TurnUsage?

    init(
        id: UUID = UUID(),
        role: Role,
        text: String,
        thinking: String = "",
        toolCalls: [ACPToolCallItem] = [],
        changedFiles: [ChangedFileRecord] = [],
        attachments: [ChatAttachment] = [],
        modelName: String = "",
        agentRoleBadge: String? = nil,
        brandOverride: AIBrand? = nil,
        handoff: AgentHandoffInfo? = nil,
        isCollabFinalResult: Bool = false,
        timestamp: Date = Date(),
        isStreaming: Bool = false,
        isThinkingActive: Bool = false,
        usage: TurnUsage? = nil
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.thinking = thinking
        self.thinkingStartedAt = nil
        self.thinkingDuration = nil
        self.toolCalls = toolCalls
        self.changedFiles = changedFiles
        self.attachments = attachments
        self.modelName = modelName
        self.agentRoleBadge = agentRoleBadge
        self.brandOverride = brandOverride
        self.handoff = handoff
        self.isCollabFinalResult = isCollabFinalResult
        self.timestamp = timestamp
        self.isStreaming = isStreaming
        self.isThinkingActive = isThinkingActive
        self.usage = usage
    }
}

// MARK: - ACP Event Stream

enum ACPStreamEvent: Sendable {
    case userMessageChunk(sessionId: String, text: String, isReplay: Bool)
    case agentThoughtChunk(sessionId: String, text: String, isReplay: Bool)
    case agentMessageChunk(sessionId: String, text: String, isReplay: Bool)
    case toolCall(sessionId: String, item: ACPToolCallItem, isReplay: Bool)
    case toolCallUpdate(sessionId: String, item: ACPToolCallItem, isReplay: Bool)
    case configOptionsUpdated(sessionId: String, options: [ACPConfigOption])
    case usageUpdated(sessionId: String, usage: ContextUsage)
    case availableCommandsUpdated(sessionId: String, commands: [ACPAvailableCommand])
    case sessionInfoUpdated(sessionId: String, title: String)
    case permissionRequested(ACPPermissionRequest)
    case processExited(status: Int32, stderrTail: String)
}

// MARK: - Read-Only Usage Report (agy usage --json)

struct AgyQuotaBucket: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let window: String
    let remainingFraction: Double
    let resetDate: Date?

    var remainingPercent: Int {
        Int((min(max(remainingFraction, 0), 1) * 100.0).rounded())
    }
}

struct AgyQuotaGroup: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let buckets: [AgyQuotaBucket]

    var isGemini: Bool {
        name.localizedCaseInsensitiveContains("gemini")
    }

    var fiveHourBucket: AgyQuotaBucket? {
        buckets.first { $0.window.lowercased() == "5h" }
    }

    var weeklyBucket: AgyQuotaBucket? {
        buckets.first { $0.window.lowercased() == "weekly" }
    }
}

struct AgyUsageReport: Equatable, Sendable {
    let groups: [AgyQuotaGroup]
    let fetchedAt: Date
}
