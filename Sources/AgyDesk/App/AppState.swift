import AppKit
import Combine
import Foundation
import SwiftUI

enum EngineConnectionState: Equatable {
    case checking
    case missingCli
    case needsLogin(String)
    case connecting
    case ready
    case error(String)
}

struct WorkspaceTab: Identifiable, Equatable {
    let id: UUID
    var title: String
    var provider: AgentProvider
    var agySessionId: String?
    var codexThreadId: String?
    var claudeSessionId: String?
    var messages: [ChatMessage]
    var draftText: String
    var attachments: [ChatAttachment]
    var collabConfig: CollabConfig
    var workingDirectory: URL
    var contextUsage: ContextUsage?

    var effectiveBrand: AIBrand {
        if collabConfig.isEnabled {
            return collabConfig.director.brand
        }
        return provider.defaultBrand
    }
}

@MainActor
final class AppState: ObservableObject {
    // MARK: - Environment & Multi-Engine Connection
    private(set) var agyBinaryPath: String?
    @Published private(set) var connectionState: EngineConnectionState = .checking
    @Published private(set) var tierName: String?
    @Published private(set) var isInstallingCli: Bool = false
    @Published private(set) var installProgressText: String = ""
    @Published private(set) var installErrorMessage: String?

    @Published var activeProvider: AgentProvider = .agy
    @Published private(set) var codexStatus = ExternalCLIStatus()
    @Published private(set) var claudeCodeStatus = ExternalCLIStatus()
    @Published var selectedCodexModel: String = "default"
    @Published var selectedCodexEffort: String = "high"
    @Published var selectedClaudeCodeModel: String = "default"
    @Published var preferredAgyGeminiModelId: String = ""
    @Published var preferredAgyClaudeModelId: String = ""
    @Published var preferClaudeCLIForTrio: Bool = false
    private(set) var activeCodexThreadId: String?
    private(set) var activeClaudeSessionId: String?

    static let codexModelChoices: [(value: String, name: String, desc: String)] = [
        ("default", "Codex 默认", "跟随 ~/.codex/config.toml 配置"),
        ("gpt-5.4", "GPT-5.4", "旗舰综合推理与代码生成"),
        ("gpt-5.4-mini", "GPT-5.4 Mini", "轻量极速编码与脚本处理"),
        ("gpt-5.3-codex", "GPT-5.3 Codex", "专为工程编码与大规模重构优化"),
        ("gpt-5.2-codex", "GPT-5.2 Codex", "经典稳定版工程编码模型"),
        ("o3", "o3", "高深度复杂推理与算法攻坚"),
        ("o4-mini", "o4-mini", "快速高性价比推理")
    ]

    static let codexEffortChoices: [(value: String, name: String)] = [
        ("default", "默认"),
        ("low", "Low"),
        ("medium", "Med"),
        ("high", "High"),
        ("xhigh", "XHigh")
    ]

    static let claudeCodeModelChoices: [(value: String, name: String, desc: String)] = [
        ("default", "Claude Code 默认", "跟随 Claude CLI 默认配置"),
        ("sonnet", "Claude Sonnet", "速度与编程质量均衡（推荐）"),
        ("opus", "Claude Opus", "最强架构与严苛审查推理"),
        ("haiku", "Claude Haiku", "轻量极速响应"),
        ("claude-sonnet-4-6", "Claude Sonnet 4.6", "指定 Sonnet 4.6 精确型号"),
        ("claude-opus-4-6", "Claude Opus 4.6", "指定 Opus 4.6 精确型号")
    ]

    // MARK: - Multi-Agent Collaboration (联动编排)
    @Published var collabConfig: CollabConfig {
        didSet {
            persistCollabConfig()
            syncCurrentTabMeta()
        }
    }
    @Published var showCollabPopover: Bool = false
    @Published private(set) var collabPhaseLabel: String = ""
    @Published private(set) var activeCollabSpeaker: CollabAgentChoice? = nil
    @Published private(set) var activeCollabSpeechSnippet: String = ""
    @Published private(set) var collabJustCompleted: Bool = false
    @Published private(set) var pendingInterjections: [String] = []

    // MARK: - Appearance & Menu Bar Behavior
    @Published var appearanceMode: AppAppearanceMode {
        didSet {
            UserDefaults.standard.set(appearanceMode.rawValue, forKey: appearanceModeKey)
            applyAppearanceMode()
        }
    }
    @Published var keepRunningInMenuBar: Bool {
        didSet {
            UserDefaults.standard.set(keepRunningInMenuBar, forKey: keepInMenuBarKey)
        }
    }

    // MARK: - Multi-Tab Workspace Sessions
    @Published private(set) var tabs: [WorkspaceTab] = []
    @Published private(set) var activeTabId: UUID

    // MARK: - Workspace & Sessions
    @Published var isSidebarVisible: Bool = true
    @Published var workingDirectory: URL
    @Published private(set) var recentWorkspaces: [URL] = []
    @Published private(set) var sessions: [ACPSessionSummary] = []
    @Published private(set) var activeSessionId: String?
    @Published private(set) var isLoadingSessions: Bool = false
    @Published private(set) var isSwitchingSession: Bool = false
    @Published var sidebarSearchText: String = ""

    // MARK: - Git Diff Inspector, Checkpoints, Auto-Verify & Rules
    @Published var showDiffInspector: Bool = false
    @Published private(set) var gitStatus: GitWorkspaceStatus = .empty
    @Published private(set) var gitDiffText: String = ""
    @Published private(set) var selectedDiffFilePath: String? = nil
    @Published private(set) var isRefreshingGit: Bool = false
    @Published private(set) var checkpoints: [GitCheckpoint] = []
    @Published private(set) var workspaceFiles: [WorkspaceFileEntry] = []
    @Published var verifyCommand: String = ""
    @Published private(set) var lastVerifyResult: VerifyRunResult? = nil
    @Published private(set) var isRunningVerify: Bool = false
    @Published private(set) var projectRuleFiles: [ProjectRuleFile] = []

    // MARK: - ACP Controls (Model / Thinking Depth / Mode / Sandbox)
    @Published private(set) var configOptions: [ACPConfigOption] = []
    @Published private(set) var availableCommands: [ACPAvailableCommand] = []
    @Published private(set) var contextUsage: ContextUsage?
    @Published private(set) var usageReport: AgyUsageReport?
    @Published var sandboxEnabled: Bool {
        didSet {
            UserDefaults.standard.set(sandboxEnabled, forKey: sandboxKey)
        }
    }

    // MARK: - Conversation Timeline & Composer
    @Published private(set) var messages: [ChatMessage] = []
    @Published private(set) var isStreaming: Bool = false
    @Published private(set) var liveStatusText: String = ""
    @Published private(set) var pendingPermission: ACPPermissionRequest?
    @Published var draftText: String = ""
    @Published var attachments: [ChatAttachment] = []
    @Published var showUsagePopover: Bool = false
    @Published private(set) var isRefreshingUsage: Bool = false
    @Published var focusSlashTrigger: Int = 0

    // MARK: - Native Auto-Updater (NotchIsland architecture)
    let updater = AppUpdaterService()

    // MARK: - NotchIsland Bridge
    @Published var notchSyncEnabled: Bool {
        didSet {
            UserDefaults.standard.set(notchSyncEnabled, forKey: notchSyncKey)
            Task { await notchBridge.setEnabled(notchSyncEnabled) }
        }
    }

    // MARK: - Private Services & Stream Coalescing
    private let acpClient = ACPClient()
    private let codexClient = CodexCLIClient()
    private let claudeCodeClient = ClaudeCodeCLIClient()
    private let notchBridge = NotchIslandBridge()

    private var activeAssistantMessageID: UUID?
    private var activeTurnTask: Task<Void, Never>?
    private var activeTurnGeneration: UInt64 = 0
    private var activeTurnStartedAt: TimeInterval = Date().timeIntervalSince1970
    private var wasCanceledByUser = false
    private var countedFileToolIDs: Set<String> = []

    // Coalesce high-frequency streaming text/thought chunks (~20ms) for 120Hz fluidity
    private var bufferedMessageDelta: String = ""
    private var bufferedThoughtDelta: String = ""
    private var flushTask: Task<Void, Never>?
    private var pendingAutoAskPrompt: String?
    private var pendingOpenSessionId: String?
    private var hasBootstrapped = false

    private let recentWorkspacesKey = "com.dwh.AgyDesk.recentWorkspaces"
    private let sandboxKey = "com.dwh.AgyDesk.sandboxEnabled"
    private let notchSyncKey = "com.dwh.AgyDesk.notchSyncEnabled"
    private let collabConfigKey = "com.dwh.AgyDesk.collabConfig"
    private let appearanceModeKey = "com.dwh.AgyDesk.appearanceMode"
    private let keepInMenuBarKey = "com.dwh.AgyDesk.keepRunningInMenuBar"
    private let verifyCommandPrefix = "com.dwh.AgyDesk.verifyCmd."

    init() {
        let initialDir = URL(fileURLWithPath: NSHomeDirectory())
        self.workingDirectory = initialDir

        if UserDefaults.standard.object(forKey: sandboxKey) == nil {
            self.sandboxEnabled = true
        } else {
            self.sandboxEnabled = UserDefaults.standard.bool(forKey: sandboxKey)
        }
        if UserDefaults.standard.object(forKey: notchSyncKey) == nil {
            self.notchSyncEnabled = true
        } else {
            self.notchSyncEnabled = UserDefaults.standard.bool(forKey: notchSyncKey)
        }
        if let rawTheme = UserDefaults.standard.string(forKey: appearanceModeKey),
           let parsedTheme = AppAppearanceMode(rawValue: rawTheme) {
            self.appearanceMode = parsedTheme
        } else {
            self.appearanceMode = .dark
        }
        if UserDefaults.standard.object(forKey: keepInMenuBarKey) == nil {
            self.keepRunningInMenuBar = true
        } else {
            self.keepRunningInMenuBar = UserDefaults.standard.bool(forKey: keepInMenuBarKey)
        }

        if let savedCollabData = UserDefaults.standard.data(forKey: collabConfigKey),
           let decoded = try? JSONDecoder().decode(CollabConfig.self, from: savedCollabData) {
            self.collabConfig = decoded
        } else {
            self.collabConfig = CollabConfig()
        }

        let firstTabId = UUID()
        self.activeTabId = firstTabId
        self.tabs = [
            WorkspaceTab(
                id: firstTabId,
                title: "新对话",
                provider: .agy,
                agySessionId: nil,
                codexThreadId: nil,
                claudeSessionId: nil,
                messages: [],
                draftText: "",
                attachments: [],
                collabConfig: self.collabConfig,
                workingDirectory: initialDir,
                contextUsage: nil
            )
        ]

        loadRecentWorkspaces()
        if !self.tabs.isEmpty {
            self.tabs[0].workingDirectory = self.workingDirectory
        }
    }

    // MARK: - Computed Properties

    var modelOption: ACPConfigOption? {
        configOptions.first { $0.id == "model" || $0.category == "model" }
    }

    var thoughtLevelOption: ACPConfigOption? {
        configOptions.first { $0.id == "thought_level" || $0.category == "thought_level" }
    }

    var modeOption: ACPConfigOption? {
        configOptions.first { $0.id == "mode" || $0.category == "mode" }
    }

    var currentModelDisplayName: String {
        switch activeProvider {
        case .agy:
            if let opt = modelOption,
               let match = opt.options.first(where: { $0.value == opt.currentValue }) {
                return match.name
            }
            return modelOption?.currentValue ?? "Gemini"
        case .codex:
            if let match = Self.codexModelChoices.first(where: { $0.value == selectedCodexModel }) {
                return match.name
            }
            return selectedCodexModel
        case .claudeCode:
            if let match = Self.claudeCodeModelChoices.first(where: { $0.value == selectedClaudeCodeModel }) {
                return match.name
            }
            return selectedClaudeCodeModel
        }
    }

    var currentModelValue: String {
        switch activeProvider {
        case .agy: return modelOption?.currentValue ?? "gemini"
        case .codex: return selectedCodexModel == "default" ? "codex" : selectedCodexModel
        case .claudeCode: return selectedClaudeCodeModel == "default" ? "claude-code" : selectedClaudeCodeModel
        }
    }

    var currentBrand: AIBrand {
        if collabConfig.isEnabled {
            return collabConfig.director.brand
        }
        switch activeProvider {
        case .agy:
            return AIBrand.resolve(modelName: currentModelValue)
        case .codex:
            return .codex
        case .claudeCode:
            return .claude
        }
    }

    var currentWorkspaceDisplayName: String {
        let home = NSHomeDirectory()
        if workingDirectory.path == home { return "~" }
        return workingDirectory.lastPathComponent
    }

    var isComposerReady: Bool {
        if collabConfig.isEnabled {
            if collabConfig.mode.isTrioMode {
                return connectionState == .ready || codexStatus.isAvailable || claudeCodeStatus.isAvailable
            }
            return isAgentChoiceAvailable(collabConfig.director) && isAgentChoiceAvailable(collabConfig.worker)
        }
        switch activeProvider {
        case .agy: return connectionState == .ready
        case .codex: return codexStatus.isAvailable
        case .claudeCode: return claudeCodeStatus.isAvailable
        }
    }

    /// Concrete model badge displayed directly under each Blob Mascot on the Huddle Stage.
    func activeModelBadge(for brand: AIBrand) -> String {
        switch brand {
        case .gemini:
            if let opt = modelOption {
                if !preferredAgyGeminiModelId.isEmpty,
                   let hit = opt.options.first(where: { $0.value == preferredAgyGeminiModelId }) {
                    return hit.name
                }
                if let current = opt.options.first(where: { $0.value == opt.currentValue }),
                   AIBrand.resolve(modelName: current.value) == .gemini {
                    return current.name
                }
                if let first = opt.options.first(where: { AIBrand.resolve(modelName: $0.value) == .gemini }) {
                    return first.name
                }
            }
            return "Gemini"

        case .codex:
            if !codexStatus.isAvailable { return "未安装 CLI" }
            let base = Self.codexModelChoices.first(where: { $0.value == selectedCodexModel })?.name ?? selectedCodexModel
            if selectedCodexEffort != "default" && !selectedCodexEffort.isEmpty {
                return "\(base) · \(selectedCodexEffort)"
            }
            return base

        case .claude:
            if preferClaudeCLIForTrio && claudeCodeStatus.isAvailable {
                return Self.claudeCodeModelChoices.first(where: { $0.value == selectedClaudeCodeModel })?.name ?? selectedClaudeCodeModel
            }
            if let opt = modelOption {
                if !preferredAgyClaudeModelId.isEmpty,
                   let hit = opt.options.first(where: { $0.value == preferredAgyClaudeModelId }) {
                    return hit.name
                }
                if let first = opt.options.first(where: { AIBrand.resolve(modelName: $0.value) == .claude }) {
                    return first.name
                }
            }
            if claudeCodeStatus.isAvailable {
                return Self.claudeCodeModelChoices.first(where: { $0.value == selectedClaudeCodeModel })?.name ?? selectedClaudeCodeModel
            }
            return "Claude"
        }
    }

    var agyGeminiModels: [ACPConfigChoice] {
        (modelOption?.options ?? []).filter { AIBrand.resolve(modelName: $0.value) == .gemini }
    }

    var agyClaudeModels: [ACPConfigChoice] {
        (modelOption?.options ?? []).filter { AIBrand.resolve(modelName: $0.value) == .claude }
    }

    var effectiveIsDarkAppearance: Bool {
        switch appearanceMode {
        case .dark: return true
        case .light: return false
        case .system:
            return NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        }
    }

    func applyAppearanceMode() {
        switch appearanceMode {
        case .dark:
            NSApp.appearance = NSAppearance(named: .darkAqua)
        case .light:
            NSApp.appearance = NSAppearance(named: .aqua)
        case .system:
            NSApp.appearance = nil
        }
        for win in NSApp.windows {
            // Skip NSStatusBarWindow (menu bar icon host), popovers, menus, and floating panels
            guard win.level == .normal,
                  win.styleMask.contains(.titled),
                  !(win is NSPanel) else {
                continue
            }
            win.backgroundColor = DeskTheme.windowBackgroundNSColor
        }
    }

    func setAppearanceModeAnimated(_ newMode: AppAppearanceMode) {
        guard newMode != appearanceMode else { return }
        let currentIsDark = effectiveIsDarkAppearance
        let targetIsDark: Bool = {
            switch newMode {
            case .dark: return true
            case .light: return false
            case .system:
                let sysDark = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
                return sysDark
            }
        }()

        if currentIsDark == targetIsDark {
            appearanceMode = newMode
            liveStatusText = "外观已切换：\(newMode.title)"
            return
        }

        ThemeSplitTransitionAnimator.performTransition(targetIsDark: targetIsDark) { [weak self] in
            self?.appearanceMode = newMode
            self?.liveStatusText = "外观已切换：\(newMode.title)"
        }
    }

    func cycleAppearanceMode() {
        let next: AppAppearanceMode = effectiveIsDarkAppearance ? .light : .dark
        setAppearanceModeAnimated(next)
    }

    var shouldShowMainChatWorkspace: Bool {
        if activeProvider == .codex && codexStatus.isAvailable { return true }
        if activeProvider == .claudeCode && claudeCodeStatus.isAvailable { return true }
        switch connectionState {
        case .checking, .connecting, .ready: return true
        case .missingCli, .needsLogin, .error: return false
        }
    }

    func isProviderAvailable(_ provider: AgentProvider) -> Bool {
        switch provider {
        case .agy: return connectionState == .ready
        case .codex: return codexStatus.isAvailable
        case .claudeCode: return claudeCodeStatus.isAvailable
        }
    }

    func isAgentChoiceAvailable(_ choice: CollabAgentChoice) -> Bool {
        switch choice {
        case .agyGemini, .agyClaude:
            return connectionState == .ready
        case .codex:
            return codexStatus.isAvailable
        case .claudeCode:
            return claudeCodeStatus.isAvailable
        }
    }

    func unavailableReason(for choice: CollabAgentChoice) -> String? {
        switch choice {
        case .agyGemini, .agyClaude:
            return connectionState == .ready ? nil : "需要 agy 引擎就绪"
        case .codex:
            return codexStatus.isAvailable ? nil : "未检测到 codex CLI"
        case .claudeCode:
            return claudeCodeStatus.isAvailable ? nil : "未检测到 claude CLI"
        }
    }

    var filteredSessions: [ACPSessionSummary] {
        let q = sidebarSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return sessions }
        return sessions.filter {
            $0.displayTitle.localizedCaseInsensitiveContains(q)
                || $0.workspaceName.localizedCaseInsensitiveContains(q)
                || $0.sessionId.localizedCaseInsensitiveContains(q)
        }
    }

    var activeSessionTitle: String {
        if let sid = activeSessionId,
           let match = sessions.first(where: { $0.sessionId == sid }) {
            return match.displayTitle
        }
        if let firstUser = messages.first(where: { $0.role == .user }) {
            return String(firstUser.text.prefix(48))
        }
        return "新对话"
    }

    // MARK: - Boot & Lifecycle

    func bootstrap() {
        guard !hasBootstrapped else { return }
        hasBootstrapped = true
        applyAppearanceMode()
        updater.onBeforeRelaunchTerminate = { [weak self] in
            self?.shutdownSync()
        }
        updater.start()
        Self.pruneOldPastedImages()
        Task {
            await notchBridge.setEnabled(notchSyncEnabled)

            // Probe Codex & Claude Code CLIs + Git & workspace files in parallel
            Task { [weak self = self] in
                await self?.refreshExternalCLIs()
            }
            Task { [weak self = self] in
                await self?.refreshGitAndFiles()
            }

            await connectAndInitialize(restoreSessionId: nil)
        }
    }

    func refreshExternalCLIs() async {
        async let codexFound: ExternalCLIStatus = Task.detached(priority: .utility) {
            if let path = ExternalCLIDiscovery.locateBinary(named: "codex") {
                let ver = await ExternalCLIDiscovery.checkVersion(binaryPath: path)
                return ExternalCLIStatus(binaryPath: path, version: ver)
            }
            return ExternalCLIStatus()
        }.value
        async let claudeFound: ExternalCLIStatus = Task.detached(priority: .utility) {
            if let path = ExternalCLIDiscovery.locateBinary(named: "claude") {
                let ver = await ExternalCLIDiscovery.checkVersion(binaryPath: path)
                return ExternalCLIStatus(binaryPath: path, version: ver)
            }
            return ExternalCLIStatus()
        }.value

        let (cStatus, clStatus) = await (codexFound, claudeFound)
        self.codexStatus = cStatus
        self.claudeCodeStatus = clStatus

        // If saved worker is unavailable, auto-fallback to an available choice cleanly
        if !isAgentChoiceAvailable(collabConfig.worker) {
            if cStatus.isAvailable {
                collabConfig.worker = .codex
            } else if clStatus.isAvailable {
                collabConfig.worker = .claudeCode
            } else {
                collabConfig.worker = (collabConfig.director == .agyGemini) ? .agyClaude : .agyGemini
            }
        }
    }

    func shutdownSync() {
        updater.stop()
        activeTurnTask?.cancel()
        flushTask?.cancel()
        ProcessSupervisor.shared.terminateAllSync()
    }

    func reconnect() {
        Task {
            await refreshExternalCLIs()
            await connectAndInitialize(restoreSessionId: activeSessionId)
        }
    }

    private func connectAndInitialize(restoreSessionId: String?) async {
        connectionState = .checking
        liveStatusText = "正在检测运行环境…"
        let agyPath = await Task.detached(priority: .userInitiated) {
            AgyCLIService.locateAgyCli()
        }.value
        guard let agyPath else {
            agyBinaryPath = nil
            liveStatusText = ""
            connectionState = .missingCli
            return
        }
        agyBinaryPath = agyPath
        connectionState = .connecting
        liveStatusText = "正在启动 AGYSpark 引擎…"

        await acpClient.setEventHandler { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleACPEvent(event)
            }
        }

        do {
            do {
                try await acpClient.start(agyPath: agyPath, sandbox: sandboxEnabled, initTimeoutSeconds: 6)
            } catch {
                liveStatusText = "正在快速重连 AGYSpark 引擎…"
                try? await Task.sleep(for: .milliseconds(180))
                try await acpClient.start(agyPath: agyPath, sandbox: sandboxEnabled, initTimeoutSeconds: 15)
            }

            Task { [weak self] in
                await self?.refreshSessionsList()
            }
            refreshUsageInBackground()

            if let sid = restoreSessionId, !sid.isEmpty {
                try await openExistingSession(sessionId: sid, cwd: workingDirectory.path)
            } else {
                try await createFreshSession(cwd: workingDirectory.path)
            }

            connectionState = .ready
            liveStatusText = ""

            if let pendingSid = pendingOpenSessionId {
                pendingOpenSessionId = nil
                if let existing = sessions.first(where: { $0.sessionId == pendingSid }) {
                    selectSession(existing)
                } else {
                    try? await openExistingSession(sessionId: pendingSid, cwd: workingDirectory.path)
                }
            } else if let pendingPrompt = pendingAutoAskPrompt {
                pendingAutoAskPrompt = nil
                draftText = pendingPrompt
                liveStatusText = "已从外部链接填入提示词，按回车确认发送"
            }
        } catch {
            liveStatusText = ""
            let msg = error.localizedDescription
            if msg.localizedCaseInsensitiveContains("auth")
                || msg.localizedCaseInsensitiveContains("login")
                || msg.localizedCaseInsensitiveContains("unauthenticated")
                || msg.localizedCaseInsensitiveContains("credential") {
                connectionState = .needsLogin(msg)
            } else {
                connectionState = .error(msg)
            }
        }
    }

    // MARK: - Provider & Collaboration Switching

    func selectProvider(_ provider: AgentProvider) {
        guard !isStreaming else { return }
        activeProvider = provider
        if provider == .codex && !codexStatus.isAvailable {
            liveStatusText = "未检测到 codex CLI，请确认已安装"
        } else if provider == .claudeCode && !claudeCodeStatus.isAvailable {
            liveStatusText = "未检测到 claude CLI，可通过 npm i -g @anthropic-ai/claude-code 安装"
        } else {
            liveStatusText = "已切换主引擎：\(provider.displayName)"
        }
        syncCurrentTabMeta()
    }

    func cycleProvider() {
        let available = AgentProvider.allCases.filter { isProviderAvailable($0) }
        guard available.count > 1 else {
            liveStatusText = "当前仅检测到一个可用引擎"
            return
        }
        let idx = available.firstIndex(of: activeProvider) ?? -1
        let next = available[(idx + 1) % available.count]
        selectProvider(next)
    }

    func toggleCollabMode() {
        collabConfig.isEnabled.toggle()
        if collabConfig.isEnabled {
            liveStatusText = "已开启多引擎联动：\(collabConfig.director.shortName) ⇄ \(collabConfig.worker.shortName)"
        } else {
            liveStatusText = "已关闭多引擎联动，回到单引擎模式"
        }
    }

    func swapCollabRoles() {
        collabConfig.swapRoles()
        liveStatusText = "已互换角色：主控/审查 \(collabConfig.director.shortName) → 执行 \(collabConfig.worker.shortName)"
    }

    private func persistCollabConfig() {
        if let data = try? JSONEncoder().encode(collabConfig) {
            UserDefaults.standard.set(data, forKey: collabConfigKey)
        }
    }

    // MARK: - Multi-Tab Management

    func addNewTab(provider: AgentProvider? = nil) {
        guard !isStreaming else {
            liveStatusText = "请等待当前任务完成或停止后再新建标签页"
            return
        }
        saveActiveTabSnapshot()

        let newId = UUID()
        let chosenProvider = provider ?? activeProvider
        let tab = WorkspaceTab(
            id: newId,
            title: "新对话",
            provider: chosenProvider,
            agySessionId: nil,
            codexThreadId: nil,
            claudeSessionId: nil,
            messages: [],
            draftText: "",
            attachments: [],
            collabConfig: collabConfig,
            workingDirectory: workingDirectory,
            contextUsage: nil
        )
        tabs.append(tab)
        activeTabId = newId

        activeProvider = chosenProvider
        messages = []
        draftText = ""
        attachments = []
        activeCodexThreadId = nil
        activeClaudeSessionId = nil
        contextUsage = nil
        cancelPendingPermissionIfNeeded()

        if chosenProvider == .agy && connectionState == .ready {
            Task {
                // Keep the previous tab's ACP session alive so switching back doesn't hit a closed session
                try? await createFreshSession(cwd: workingDirectory.path, closePrevious: false)
                saveActiveTabSnapshot()
            }
        }
    }

    func selectTab(_ tabId: UUID) {
        guard tabId != activeTabId, !isStreaming else { return }
        guard let target = tabs.first(where: { $0.id == tabId }) else { return }

        saveActiveTabSnapshot()
        activeTabId = tabId

        activeProvider = target.provider
        messages = target.messages
        draftText = target.draftText
        attachments = target.attachments
        collabConfig = target.collabConfig
        activeCodexThreadId = target.codexThreadId
        activeClaudeSessionId = target.claudeSessionId
        contextUsage = target.contextUsage
        cancelPendingPermissionIfNeeded()

        if target.workingDirectory != workingDirectory {
            selectWorkingDirectorySilently(target.workingDirectory)
            Task { await refreshGitAndFiles() }
        }

        if let sid = target.agySessionId, !sid.isEmpty, sid != activeSessionId, connectionState == .ready {
            activeSessionId = sid
            Task {
                if target.messages.isEmpty {
                    try? await openExistingSession(sessionId: sid, cwd: target.workingDirectory.path)
                }
            }
        } else if target.agySessionId == nil && target.provider == .agy && connectionState == .ready {
            Task {
                try? await createFreshSession(cwd: target.workingDirectory.path, closePrevious: false)
                saveActiveTabSnapshot()
            }
        }
    }

    func closeTab(_ tabId: UUID) {
        guard tabs.count > 1, !isStreaming else { return }
        guard let idx = tabs.firstIndex(where: { $0.id == tabId }) else { return }
        let removedTab = tabs[idx]
        let wasActive = (tabId == activeTabId)
        tabs.remove(at: idx)

        // Close the removed tab's ACP session if no remaining tab references it
        if let closedSid = removedTab.agySessionId,
           !closedSid.isEmpty,
           !tabs.contains(where: { $0.agySessionId == closedSid }) {
            Task { await acpClient.closeSession(sessionId: closedSid) }
        }

        if wasActive {
            cancelPendingPermissionIfNeeded()
            let nextIdx = min(idx, tabs.count - 1)
            let nextTab = tabs[nextIdx]
            activeTabId = nextTab.id
            activeProvider = nextTab.provider
            activeSessionId = nextTab.agySessionId
            messages = nextTab.messages
            draftText = nextTab.draftText
            attachments = nextTab.attachments
            collabConfig = nextTab.collabConfig
            activeCodexThreadId = nextTab.codexThreadId
            activeClaudeSessionId = nextTab.claudeSessionId
            contextUsage = nextTab.contextUsage
            if nextTab.workingDirectory != workingDirectory {
                selectWorkingDirectorySilently(nextTab.workingDirectory)
                Task { await refreshGitAndFiles() }
            }
            if nextTab.agySessionId == nil && nextTab.provider == .agy && connectionState == .ready {
                Task {
                    try? await createFreshSession(cwd: nextTab.workingDirectory.path, closePrevious: false)
                    saveActiveTabSnapshot()
                }
            }
        }
    }

    private func saveActiveTabSnapshot() {
        guard let idx = tabs.firstIndex(where: { $0.id == activeTabId }) else { return }
        tabs[idx].title = activeSessionTitle
        tabs[idx].provider = activeProvider
        tabs[idx].agySessionId = activeSessionId
        tabs[idx].codexThreadId = activeCodexThreadId
        tabs[idx].claudeSessionId = activeClaudeSessionId
        tabs[idx].messages = messages
        tabs[idx].draftText = draftText
        tabs[idx].attachments = attachments
        tabs[idx].collabConfig = collabConfig
        tabs[idx].workingDirectory = workingDirectory
        tabs[idx].contextUsage = contextUsage
    }

    private func syncCurrentTabMeta() {
        guard let idx = tabs.firstIndex(where: { $0.id == activeTabId }) else { return }
        tabs[idx].title = activeSessionTitle
        tabs[idx].provider = activeProvider
        tabs[idx].collabConfig = collabConfig
        tabs[idx].workingDirectory = workingDirectory
    }

    // MARK: - Git Diff, Checkpoints & Workspace File Index

    func refreshGitAndFiles() async {
        let cwd = workingDirectory.path
        isRefreshingGit = true
        defer { isRefreshingGit = false }

        async let statusTask = GitWorkspaceService.fetchStatus(cwd: cwd)
        async let filesTask = GitWorkspaceService.listWorkspaceFiles(cwd: cwd)

        let (status, files) = await (statusTask, filesTask)
        self.gitStatus = status
        self.workspaceFiles = files
        await refreshVerifyAndRulesForCurrentWorkspaceAsync()

        if showDiffInspector {
            let targetFile = selectedDiffFilePath.flatMap { path in
                status.changes.contains(where: { $0.path == path }) ? path : nil
            }
            self.selectedDiffFilePath = targetFile
            self.gitDiffText = await GitWorkspaceService.fetchUnifiedDiff(cwd: cwd, filePath: targetFile)
        }
    }

    func openDiffInspector(filePath: String? = nil) {
        selectedDiffFilePath = filePath
        showDiffInspector = true
        Task {
            await refreshGitAndFiles()
        }
    }

    func selectDiffFile(_ relativePath: String?) {
        selectedDiffFilePath = relativePath
        Task {
            gitDiffText = await GitWorkspaceService.fetchUnifiedDiff(cwd: workingDirectory.path, filePath: relativePath)
        }
    }

    func createManualCheckpoint(label: String? = nil) {
        let title = label ?? "手动快照 \(Self.shortTimeString(Date()))"
        Task {
            if let cp = await GitWorkspaceService.createCheckpoint(cwd: workingDirectory.path, label: title) {
                checkpoints.insert(cp, at: 0)
                if checkpoints.count > 12 {
                    checkpoints = Array(checkpoints.prefix(12))
                }
                liveStatusText = "已创建 Git 快照：\(cp.label)"
            } else {
                liveStatusText = "当前目录不是 Git 仓库，无法创建快照"
            }
        }
    }

    func revertGitFile(_ relativePath: String) {
        Task {
            let ok = await GitWorkspaceService.revertSingleFile(cwd: workingDirectory.path, relativePath: relativePath)
            liveStatusText = ok ? "已撤销文件改动：\(relativePath)" : "撤销失败：\(relativePath)"
            await refreshGitAndFiles()
        }
    }

    func restoreCheckpoint(_ checkpoint: GitCheckpoint) {
        Task {
            let ok = await GitWorkspaceService.restoreCheckpoint(cwd: workingDirectory.path, checkpoint: checkpoint)
            liveStatusText = ok ? "已回滚至快照：\(checkpoint.label)" : "回滚快照失败"
            await refreshGitAndFiles()
        }
    }

    // MARK: - Auto-Verify Build Gate, Rules & Context Compaction

    func refreshVerifyAndRulesForCurrentWorkspace() {
        Task {
            await refreshVerifyAndRulesForCurrentWorkspaceAsync()
        }
    }

    func refreshVerifyAndRulesForCurrentWorkspaceAsync() async {
        let cwd = workingDirectory.path
        let savedCmd = UserDefaults.standard.string(forKey: verifyCommandPrefix + cwd)
        let (detectedCmd, rules) = await Task.detached(priority: .utility) {
            let cmd = savedCmd ?? WorkspaceVerifyService.detectDefaultCommand(cwd: cwd)
            let scanned = WorkspaceVerifyService.scanRuleFiles(cwd: cwd)
            return (cmd, scanned)
        }.value
        guard workingDirectory.path == cwd else { return }
        verifyCommand = detectedCmd
        projectRuleFiles = rules
    }

    func saveVerifyCommand(_ cmd: String) {
        verifyCommand = cmd
        UserDefaults.standard.set(cmd, forKey: verifyCommandPrefix + workingDirectory.path)
    }

    func runManualVerify() {
        let cmd = verifyCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cmd.isEmpty, !isRunningVerify else { return }
        isRunningVerify = true
        liveStatusText = "正在运行验证：\(cmd)…"
        Task {
            let res = await WorkspaceVerifyService.runVerify(command: cmd, cwd: workingDirectory.path)
            self.lastVerifyResult = res
            self.isRunningVerify = false
            self.liveStatusText = res.succeeded
                ? "✅ 验证通过（\(String(format: "%.1fs", res.durationSeconds))）"
                : "❌ 验证失败（exit \(res.exitCode)）"
        }
    }

    func compactCurrentConversation() {
        guard let agyPath = agyBinaryPath, let sid = activeSessionId, !isStreaming else {
            liveStatusText = "当前会话暂不支持压缩"
            return
        }
        liveStatusText = "正在压缩会话上下文…"
        Task {
            let res = await AgyCLIService.compactConversation(agyPath: agyPath, sessionId: sid)
            if res.ok {
                liveStatusText = "上下文压缩完成"
                try? await openExistingSession(sessionId: sid, cwd: workingDirectory.path)
            } else {
                liveStatusText = res.message.isEmpty ? "上下文压缩失败" : "压缩失败：\(String(res.message.prefix(80)))"
            }
        }
    }

    func submitInterjection(_ rawText: String) {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, isStreaming, collabConfig.isEnabled else { return }
        pendingInterjections.append(trimmed)
        liveStatusText = "已收到你的插话，下一轮立即生效！"
        appendHandoffCard(
            fromLabel: "你（中途插话）",
            fromBrand: .gemini,
            toLabel: "小团子们",
            toBrand: .codex,
            stageTitle: "收到主人插话补充",
            detail: trimmed,
            verdict: .info
        )
    }

    // MARK: - CLI Installation (Explicit User Consent Only)

    func installCliWithConsent() {
        guard !isInstallingCli else { return }
        isInstallingCli = true
        installErrorMessage = nil
        installProgressText = "正在下载官方 Antigravity CLI 安装脚本…"

        Task { [weak self] in
            guard let self else { return }
            let outcome = await AgyCLIService.installCliWithUserConsent { [weak self] line in
                Task { @MainActor [weak self] in
                    self?.installProgressText = line
                }
            }
            self.isInstallingCli = false
            switch outcome {
            case .success:
                self.installProgressText = ""
                await self.connectAndInitialize(restoreSessionId: nil)
            case .failure(let err):
                self.installProgressText = ""
                self.installErrorMessage = err.localizedDescription
            }
        }
    }

    func openTerminalLogin() {
        AgyCLIService.openTerminalForLogin(agyPath: agyBinaryPath)
    }

    // MARK: - Workspace Management

    func pickWorkingDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = workingDirectory
        panel.prompt = "选择工作区"
        if panel.runModal() == .OK, let url = panel.url {
            selectWorkingDirectory(url)
        }
    }

    func selectWorkingDirectory(_ url: URL) {
        let standardized = url.standardizedFileURL
        workingDirectory = standardized
        recentWorkspaces.removeAll { $0.standardizedFileURL == standardized }
        recentWorkspaces.insert(standardized, at: 0)
        if recentWorkspaces.count > 8 {
            recentWorkspaces = Array(recentWorkspaces.prefix(8))
        }
        UserDefaults.standard.set(recentWorkspaces.map(\.path), forKey: recentWorkspacesKey)
        syncCurrentTabMeta()

        Task { await refreshGitAndFiles() }

        if messages.isEmpty && !isStreaming && connectionState == .ready {
            Task {
                try? await createFreshSession(cwd: standardized.path)
            }
        }
    }

    private func loadRecentWorkspaces() {
        let paths = UserDefaults.standard.stringArray(forKey: recentWorkspacesKey) ?? []
        let fm = FileManager.default
        let valid = paths.compactMap { path -> URL? in
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { return nil }
            return URL(fileURLWithPath: path)
        }
        recentWorkspaces = Array(valid.prefix(8))
        if let first = recentWorkspaces.first {
            workingDirectory = first
        } else {
            let cwd = fm.currentDirectoryPath
            let candidate = (cwd != "/" && fm.fileExists(atPath: cwd))
                ? URL(fileURLWithPath: cwd)
                : URL(fileURLWithPath: NSHomeDirectory())
            workingDirectory = candidate
            recentWorkspaces = [candidate]
        }
    }

    // MARK: - Session Management

    func refreshSessionsList() async {
        isLoadingSessions = true
        defer { isLoadingSessions = false }
        if let list = try? await acpClient.listSessions() {
            self.sessions = list
        }
    }

    func startNewConversation() {
        if isStreaming {
            stopGeneration()
        }
        activeCodexThreadId = nil
        activeClaudeSessionId = nil
        messages = []
        contextUsage = nil
        pendingPermission = nil
        collabPhaseLabel = ""
        syncCurrentTabMeta()

        if connectionState == .ready {
            Task {
                do {
                    try await createFreshSession(cwd: workingDirectory.path)
                    saveActiveTabSnapshot()
                } catch {
                    liveStatusText = "新建对话失败：\(error.localizedDescription)"
                }
            }
        }
    }

    func selectSession(_ summary: ACPSessionSummary) {
        guard connectionState == .ready, summary.sessionId != activeSessionId else { return }
        if isStreaming {
            stopGeneration()
        }
        activeProvider = .agy
        activeCodexThreadId = nil
        activeClaudeSessionId = nil
        Task {
            do {
                let targetCwd: String
                var isDir: ObjCBool = false
                if !summary.cwd.isEmpty,
                   FileManager.default.fileExists(atPath: summary.cwd, isDirectory: &isDir),
                   isDir.boolValue {
                    targetCwd = summary.cwd
                    selectWorkingDirectorySilently(URL(fileURLWithPath: summary.cwd))
                    await refreshGitAndFiles()
                } else {
                    targetCwd = workingDirectory.path
                }
                try await openExistingSession(sessionId: summary.sessionId, cwd: targetCwd)
                saveActiveTabSnapshot()
            } catch {
                messages.append(ChatMessage(role: .error, text: "加载历史会话失败：\(error.localizedDescription)"))
            }
        }
    }

    func deleteSession(_ summary: ACPSessionSummary) {
        guard let agyPath = agyBinaryPath else { return }
        let wasActive = (summary.sessionId == activeSessionId)
        Task {
            let ok = await AgyCLIService.deleteConversation(agyPath: agyPath, sessionId: summary.sessionId)
            if ok {
                sessions.removeAll { $0.sessionId == summary.sessionId }
                if wasActive {
                    try? await createFreshSession(cwd: workingDirectory.path)
                }
            }
        }
    }

    private func selectWorkingDirectorySilently(_ url: URL) {
        let standardized = url.standardizedFileURL
        workingDirectory = standardized
        recentWorkspaces.removeAll { $0.standardizedFileURL == standardized }
        recentWorkspaces.insert(standardized, at: 0)
        if recentWorkspaces.count > 8 {
            recentWorkspaces = Array(recentWorkspaces.prefix(8))
        }
        UserDefaults.standard.set(recentWorkspaces.map(\.path), forKey: recentWorkspacesKey)
    }

    private func createFreshSession(cwd: String, closePrevious: Bool = true) async throws {
        isSwitchingSession = true
        defer { isSwitchingSession = false }

        clearBufferedDeltas()
        cancelPendingPermissionIfNeeded()
        messages = []
        countedFileToolIDs.removeAll()
        contextUsage = nil
        liveStatusText = ""

        if closePrevious, let prevId = activeSessionId,
           !tabs.contains(where: { $0.id != activeTabId && $0.agySessionId == prevId }) {
            await acpClient.closeSession(sessionId: prevId)
        }

        let initRes = try await acpClient.newSession(cwd: cwd)
        applySessionInit(initRes)
    }

    private func openExistingSession(sessionId: String, cwd: String) async throws {
        isSwitchingSession = true
        defer { isSwitchingSession = false }

        clearBufferedDeltas()
        cancelPendingPermissionIfNeeded()
        messages = []
        countedFileToolIDs.removeAll()
        contextUsage = nil
        liveStatusText = "正在回放历史记录…"

        if let prevId = activeSessionId, prevId != sessionId,
           !tabs.contains(where: { $0.id != activeTabId && $0.agySessionId == prevId }) {
            await acpClient.closeSession(sessionId: prevId)
        }

        activeSessionId = sessionId
        let initRes = try await acpClient.loadSession(sessionId: sessionId, cwd: cwd)
        flushBufferedDeltasNow()
        applySessionInit(initRes)

        for idx in messages.indices {
            messages[idx].isStreaming = false
            messages[idx].isThinkingActive = false
        }
        liveStatusText = ""
    }

    private func applySessionInit(_ initRes: ACPSessionInitResult) {
        activeSessionId = initRes.sessionId
        if !initRes.configOptions.isEmpty {
            configOptions = initRes.configOptions
        }
        if let tier = initRes.tierName, !tier.isEmpty {
            tierName = tier
        }
    }

    // MARK: - Live Config Switching (Model / Effort / Mode / Sandbox)

    func updateConfigOption(configId: String, value: String) {
        guard let sid = activeSessionId, connectionState == .ready else { return }
        Task {
            do {
                let updated = try await acpClient.setConfigOption(sessionId: sid, configId: configId, value: value)
                if !updated.isEmpty {
                    self.configOptions = updated
                }
            } catch {
                self.liveStatusText = "参数切换失败：\(error.localizedDescription)"
            }
        }
    }

    func toggleSandbox(_ enabled: Bool) {
        guard enabled != sandboxEnabled else { return }
        sandboxEnabled = enabled
        if isStreaming {
            stopGeneration()
        }
        if activeProvider == .agy && connectionState == .ready {
            let sidToRestore = messages.isEmpty ? nil : activeSessionId
            Task {
                await connectAndInitialize(restoreSessionId: sidToRestore)
            }
        } else {
            liveStatusText = enabled ? "已开启安全沙箱模式" : "已切换为标准终端模式"
        }
    }

    // MARK: - Prompt Execution (Single-Engine & Multi-Agent Collab)

    func sendCurrentDraft() {
        let trimmed = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        if isStreaming && collabConfig.isEnabled && !trimmed.isEmpty {
            draftText = ""
            submitInterjection(trimmed)
            return
        }
        guard (!trimmed.isEmpty || !attachments.isEmpty), !isStreaming else { return }
        guard isComposerReady else { return }

        let outgoingAttachments = attachments
        draftText = ""
        attachments = []

        sendPrompt(text: trimmed, attachments: outgoingAttachments)
    }

    func sendPrompt(text: String, attachments: [ChatAttachment] = []) {
        guard !isStreaming else { return }

        if collabConfig.isEnabled {
            startCollabTurn(userPrompt: text, attachments: attachments)
            return
        }

        switch activeProvider {
        case .agy:
            startAgySingleTurn(text: text, attachments: attachments)
        case .codex:
            startExternalSingleTurn(provider: .codex, text: text, attachments: attachments)
        case .claudeCode:
            startExternalSingleTurn(provider: .claudeCode, text: text, attachments: attachments)
        }
    }

    private func startAgySingleTurn(text: String, attachments: [ChatAttachment]) {
        guard let sid = activeSessionId, connectionState == .ready else { return }

        wasCanceledByUser = false
        activeTurnGeneration &+= 1
        cancelPendingPermissionIfNeeded()
        activeTurnStartedAt = Date().timeIntervalSince1970

        let userMsg = ChatMessage(role: .user, text: text, attachments: attachments, timestamp: Date())
        messages.append(userMsg)
        syncCurrentTabMeta()

        let assistantMsg = ChatMessage(
            role: .assistant,
            text: "",
            modelName: currentModelDisplayName,
            brandOverride: currentBrand,
            timestamp: Date(),
            isStreaming: true
        )
        messages.append(assistantMsg)
        activeAssistantMessageID = assistantMsg.id
        isStreaming = true
        liveStatusText = "正在思考…"

        syncToNotchIsland(
            status: .running,
            focus: "正在思考与规划…",
            lastTool: "",
            lastError: "",
            alertKind: nil,
            alertTitle: nil,
            alertSubtitle: nil
        )

        activeTurnTask?.cancel()
        activeTurnTask = Task { [weak self] in
            guard let self else { return }
            let expandedPrompt = await self.expandSpecialMentions(in: text)
            do {
                let result = try await self.acpClient.sendPrompt(
                    sessionId: sid,
                    text: expandedPrompt,
                    attachments: attachments
                )
                self.finishTurn(result: result, userPrompt: text)
                await self.refreshGitAndFiles()
            } catch is CancellationError {
                self.finalizeCanceledTurn()
            } catch {
                self.finalizeErrorTurn(error.localizedDescription)
            }
        }
    }

    private func startExternalSingleTurn(provider: AgentProvider, text: String, attachments: [ChatAttachment]) {
        wasCanceledByUser = false
        activeTurnGeneration &+= 1
        cancelPendingPermissionIfNeeded()
        activeTurnStartedAt = Date().timeIntervalSince1970

        let userMsg = ChatMessage(role: .user, text: text, attachments: attachments, timestamp: Date())
        messages.append(userMsg)
        syncCurrentTabMeta()

        let modelTitle = currentModelDisplayName
        let brand = provider.defaultBrand
        let assistantMsg = ChatMessage(
            role: .assistant,
            text: "",
            modelName: modelTitle,
            agentRoleBadge: provider.shortName,
            brandOverride: brand,
            timestamp: Date(),
            isStreaming: true
        )
        messages.append(assistantMsg)
        activeAssistantMessageID = assistantMsg.id
        isStreaming = true
        liveStatusText = "\(provider.shortName) 正在执行…"

        syncToNotchIsland(
            status: .running,
            focus: "\(provider.shortName) 执行中…",
            lastTool: "",
            lastError: "",
            alertKind: nil,
            alertTitle: nil,
            alertSubtitle: nil
        )

        activeTurnTask?.cancel()
        activeTurnTask = Task { [weak self] in
            guard let self else { return }
            let expandedPrompt = await self.expandSpecialMentions(in: text)
            do {
                let extRes = try await self.executeExternalEngine(
                    provider: provider,
                    prompt: expandedPrompt,
                    attachments: attachments,
                    readOnlyHint: false
                )
                if extRes.wasCanceled || self.wasCanceledByUser {
                    self.finalizeCanceledTurn()
                } else {
                    let acpResult = ACPPromptResult(stopReason: "end_turn", usage: extRes.usage)
                    self.finishTurn(result: acpResult, userPrompt: text)
                    await self.refreshGitAndFiles()
                }
            } catch is CancellationError {
                self.finalizeCanceledTurn()
            } catch {
                self.finalizeErrorTurn(error.localizedDescription)
            }
        }
    }

    // MARK: - Multi-Agent Collaboration Orchestrator (联动执行闭环)

    private func startCollabTurn(userPrompt: String, attachments: [ChatAttachment]) {
        let cfg = collabConfig
        if !cfg.mode.isTrioMode {
            guard isAgentChoiceAvailable(cfg.director), isAgentChoiceAvailable(cfg.worker) else {
                messages.append(ChatMessage(
                    role: .error,
                    text: "协作引擎尚未就绪，请检查 \(cfg.director.displayName) 与 \(cfg.worker.displayName) 的 CLI 状态。"
                ))
                return
            }
        } else {
            guard isComposerReady else {
                messages.append(ChatMessage(role: .error, text: "暂无可用引擎执行铁三角协同，请检查 CLI 连接状态。"))
                return
            }
        }

        wasCanceledByUser = false
        activeTurnGeneration &+= 1
        cancelPendingPermissionIfNeeded()
        collabJustCompleted = false
        pendingInterjections = []
        activeCollabSpeaker = nil
        activeCollabSpeechSnippet = ""
        activeTurnStartedAt = Date().timeIntervalSince1970
        isStreaming = true

        let userMsg = ChatMessage(role: .user, text: userPrompt, attachments: attachments, timestamp: Date())
        messages.append(userMsg)
        syncCurrentTabMeta()

        activeTurnTask?.cancel()
        activeTurnTask = Task { [weak self] in
            guard let self else { return }
            let expandedPrompt = await self.expandSpecialMentions(in: userPrompt)

            // Auto-create non-destructive Git Checkpoint before collaborative edits
            if cfg.mode != .dualDebate && cfg.mode != .trioRoundtable,
               let cp = await GitWorkspaceService.createCheckpoint(cwd: self.workingDirectory.path, label: "联动前快照 · \(String(userPrompt.prefix(20)))") {
                self.checkpoints.insert(cp, at: 0)
                if self.checkpoints.count > 12 {
                    self.checkpoints = Array(self.checkpoints.prefix(12))
                }
            }

            do {
                switch cfg.mode {
                case .trioPipeline:
                    try await self.runTrioPipelineWorkflow(
                        userPrompt: expandedPrompt,
                        attachments: attachments,
                        cfg: cfg
                    )
                case .trioRoundtable:
                    try await self.runTrioRoundtableWorkflow(
                        userPrompt: expandedPrompt,
                        attachments: attachments,
                        cfg: cfg
                    )
                case .planExecuteReview:
                    try await self.runPlanExecuteReviewLoop(
                        userPrompt: expandedPrompt,
                        attachments: attachments,
                        cfg: cfg
                    )
                case .executeThenReview:
                    try await self.runExecuteThenReviewLoop(
                        userPrompt: expandedPrompt,
                        attachments: attachments,
                        cfg: cfg
                    )
                case .dualDebate:
                    try await self.runDualDebateWorkflow(
                        userPrompt: expandedPrompt,
                        attachments: attachments,
                        cfg: cfg
                    )
                }

                if self.wasCanceledByUser {
                    self.finalizeCollabCanceled()
                } else {
                    self.finalizeCollabSuccess(userPrompt: userPrompt, cfg: cfg)
                }
                await self.refreshGitAndFiles()
            } catch is CancellationError {
                self.finalizeCollabCanceled()
            } catch {
                self.finalizeErrorTurn("多引擎联动中断：\(error.localizedDescription)")
                self.collabPhaseLabel = ""
            }
        }
    }

    private func resolveTrioRoles() -> (planner: CollabAgentChoice, coder: CollabAgentChoice, reviewer: CollabAgentChoice) {
        let planner: CollabAgentChoice = connectionState == .ready ? .agyGemini : (codexStatus.isAvailable ? .codex : .claudeCode)
        let coder: CollabAgentChoice = codexStatus.isAvailable ? .codex : (connectionState == .ready ? .agyGemini : .claudeCode)
        let reviewer: CollabAgentChoice = {
            if preferClaudeCLIForTrio && claudeCodeStatus.isAvailable { return .claudeCode }
            if connectionState == .ready { return .agyClaude }
            if claudeCodeStatus.isAvailable { return .claudeCode }
            return planner
        }()
        return (planner, coder, reviewer)
    }

    /// 3-Blob Trio Pipeline: Gemini (Architect) -> Codex (Coder + Auto-Verify Self-Heal) -> Claude (Reviewer & Final Delivery)
    private func runTrioPipelineWorkflow(
        userPrompt: String,
        attachments: [ChatAttachment],
        cfg: CollabConfig
    ) async throws {
        let roles = resolveTrioRoles()

        // Stage 1: Gemini plans architecture
        collabPhaseLabel = "1/3 \(roles.planner.shortName) 架构拆解与派单"
        let planPrompt = CollabPrompts.directorPlanPrompt(
            userRequest: userPrompt,
            workerName: roles.coder.displayName,
            cwd: workingDirectory.path
        )
        let planText = try await runAgentStep(
            choice: roles.planner,
            roleBadge: "架构总监 · 规划拆解",
            prompt: planPrompt,
            attachments: attachments,
            readOnlyHint: true
        )
        if wasCanceledByUser { throw CancellationError() }

        appendHandoffCard(
            from: roles.planner,
            to: roles.coder,
            stageTitle: "架构方案已定 → 编码落地",
            detail: "\(roles.planner.shortName) 完成规划，交由 \(roles.coder.shortName) 动手实现",
            verdict: .info
        )

        // Stage 2: Codex codes + Auto-Verify self-heal
        collabPhaseLabel = "2/3 \(roles.coder.shortName) 编码实现"
        let execPrompt = CollabPrompts.workerExecutePrompt(
            userRequest: userPrompt,
            directorPlan: planText,
            directorName: roles.planner.displayName
        )
        var workerReport = try await runAgentStep(
            choice: roles.coder,
            roleBadge: "主力开发 · 编码落地",
            prompt: execPrompt,
            attachments: [],
            readOnlyHint: false
        )
        if wasCanceledByUser { throw CancellationError() }

        let (healedReport, verifyRes) = try await runAutoVerifyAndSelfHeal(
            userPrompt: userPrompt,
            worker: roles.coder,
            currentReport: workerReport,
            cfg: cfg
        )
        workerReport = healedReport

        // Stage 3: Claude reviews Diff + Verify result & delivers final card (with rework loop)
        var reviewCfg = cfg
        reviewCfg.director = roles.reviewer
        reviewCfg.worker = roles.coder
        try await runReviewAndFixLoop(
            userPrompt: userPrompt,
            initialWorkerReport: workerReport,
            initialVerifyResult: verifyRes,
            cfg: reviewCfg
        )
    }

    /// 3-Blob Trio Roundtable Debate: Gemini -> Codex -> Claude (all 3 question & challenge each other, Claude synthesizes final verdict!)
    private func runTrioRoundtableWorkflow(
        userPrompt: String,
        attachments: [ChatAttachment],
        cfg: CollabConfig
    ) async throws {
        let roles = resolveTrioRoles()

        collabPhaseLabel = "1/3 \(roles.planner.shortName) 抛砖引玉并提问"
        let geminiText = try await runAgentStep(
            choice: roles.planner,
            roleBadge: "Gemini · 架构视角与提问",
            prompt: CollabPrompts.trioRoundtableGeminiPrompt(userRequest: userPrompt),
            attachments: attachments,
            readOnlyHint: true
        )
        if wasCanceledByUser { throw CancellationError() }

        appendHandoffCard(
            from: roles.planner,
            to: roles.coder,
            stageTitle: "抛出追问 → 工程挑刺",
            detail: "\(roles.planner.shortName) 发表主张并向伙伴提问，轮到 \(roles.coder.shortName) 接招",
            verdict: .info
        )

        collabPhaseLabel = "2/3 \(roles.coder.shortName) 工程回应与反问"
        let codexText = try await runAgentStep(
            choice: roles.coder,
            roleBadge: "Codex · 工程挑刺与反问",
            prompt: CollabPrompts.trioRoundtableCodexPrompt(userRequest: userPrompt, geminiOpinion: geminiText),
            attachments: [],
            readOnlyHint: true
        )
        if wasCanceledByUser { throw CancellationError() }

        appendHandoffCard(
            from: roles.coder,
            to: roles.reviewer,
            stageTitle: "交锋完毕 → 压轴裁决",
            detail: "轮到 \(roles.reviewer.shortName) 综合评判双方观点并输出最终结论",
            verdict: .approved
        )

        collabPhaseLabel = "3/3 \(roles.reviewer.shortName) 压轴裁决与定稿"
        _ = try await runAgentStep(
            choice: roles.reviewer,
            roleBadge: "Claude · 三方会诊最终裁决",
            prompt: CollabPrompts.trioRoundtableClaudeFinalPrompt(
                userRequest: userPrompt,
                geminiOpinion: geminiText,
                codexOpinion: codexText,
                reviewStyle: cfg.reviewStyle
            ),
            attachments: [],
            readOnlyHint: true,
            isFinalDeliverableCandidate: true
        )
        markLastAssistantAsCollabFinalResult()
    }

    /// Runs the configured project verify command (e.g., `swift build`, `npm run build`) and lets Worker self-heal if broken.
    private func runAutoVerifyAndSelfHeal(
        userPrompt: String,
        worker: CollabAgentChoice,
        currentReport: String,
        cfg: CollabConfig
    ) async throws -> (report: String, verifyResult: VerifyRunResult?) {
        let cmd = verifyCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cfg.autoVerifyBuild, !cmd.isEmpty else {
            return (currentReport, nil)
        }

        var latestReport = currentReport

        for attempt in 1...2 {
            if wasCanceledByUser { throw CancellationError() }
            collabPhaseLabel = "自动验证：`\(cmd)`…"
            activeCollabSpeaker = worker
            activeCollabSpeechSnippet = "正在跑 `\(cmd)` 验证编译…"
            isRunningVerify = true
            let res = await WorkspaceVerifyService.runVerify(command: cmd, cwd: workingDirectory.path)
            isRunningVerify = false
            lastVerifyResult = res

            if res.succeeded {
                appendHandoffCard(
                    from: worker,
                    to: worker,
                    stageTitle: "✅ 自动验证通过（\(String(format: "%.1fs", res.durationSeconds))）",
                    detail: "命令 `\(cmd)` 绿灯通过，准备送审",
                    verdict: .approved
                )
                return (latestReport, res)
            }

            appendHandoffCard(
                from: worker,
                to: worker,
                stageTitle: "⚠️ 自动验证失败（exit \(res.exitCode)）→ 第 \(attempt) 次自愈",
                detail: "检测到编译/测试错误，自动交回 \(worker.shortName) 立刻自愈修复",
                verdict: .changesRequested
            )

            collabPhaseLabel = "\(worker.shortName) 自动修复编译报错（\(attempt)/2）"
            activeCollabSpeechSnippet = "验证报错了，我马上修！"
            let healPrompt = CollabPrompts.autoVerifyHealPrompt(
                userRequest: userPrompt,
                command: cmd,
                exitCode: res.exitCode,
                errorOutput: res.outputTail,
                attempt: attempt
            )
            latestReport = try await runAgentStep(
                choice: worker,
                roleBadge: "主力开发 · 验证自愈 \(attempt)/2",
                prompt: healPrompt,
                attachments: [],
                readOnlyHint: false
            )
        }

        // Final re-check after 2nd self-heal
        let finalCheck = await WorkspaceVerifyService.runVerify(command: cmd, cwd: workingDirectory.path)
        lastVerifyResult = finalCheck
        return (latestReport, finalCheck)
    }

    private func runPlanExecuteReviewLoop(
        userPrompt: String,
        attachments: [ChatAttachment],
        cfg: CollabConfig
    ) async throws {
        // Stage 1: Director plans & delegates (read-only)
        collabPhaseLabel = "1/3 \(cfg.director.shortName) 规划派单"
        let planPrompt = CollabPrompts.directorPlanPrompt(
            userRequest: userPrompt,
            workerName: cfg.worker.displayName,
            cwd: workingDirectory.path
        )
        let planText = try await runAgentStep(
            choice: cfg.director,
            roleBadge: "架构总监 · 规划派单",
            prompt: planPrompt,
            attachments: attachments,
            readOnlyHint: true
        )
        if wasCanceledByUser { throw CancellationError() }

        appendHandoffCard(
            from: cfg.director,
            to: cfg.worker,
            stageTitle: "派发技术方案 → 动手实现",
            detail: "\(cfg.director.shortName) 已完成需求拆解，现交由 \(cfg.worker.shortName) 在工作区编码落地",
            verdict: .info
        )

        // Stage 2: Worker executes
        collabPhaseLabel = "2/3 \(cfg.worker.shortName) 编码执行"
        let execPrompt = CollabPrompts.workerExecutePrompt(
            userRequest: userPrompt,
            directorPlan: planText,
            directorName: cfg.director.displayName
        )
        let latestWorkerReport = try await runAgentStep(
            choice: cfg.worker,
            roleBadge: "主力开发 · 编码执行",
            prompt: execPrompt,
            attachments: [],
            readOnlyHint: false
        )
        if wasCanceledByUser { throw CancellationError() }

        let (healedReport, verifyRes) = try await runAutoVerifyAndSelfHeal(
            userPrompt: userPrompt,
            worker: cfg.worker,
            currentReport: latestWorkerReport,
            cfg: cfg
        )

        // Stage 3: Diff Review & Optional Auto-Fix Loop
        try await runReviewAndFixLoop(
            userPrompt: userPrompt,
            initialWorkerReport: healedReport,
            initialVerifyResult: verifyRes,
            cfg: cfg
        )
    }

    private func runExecuteThenReviewLoop(
        userPrompt: String,
        attachments: [ChatAttachment],
        cfg: CollabConfig
    ) async throws {
        collabPhaseLabel = "1/2 \(cfg.worker.shortName) 编码执行"
        let workerReport = try await runAgentStep(
            choice: cfg.worker,
            roleBadge: "主力开发 · 直接执行",
            prompt: userPrompt,
            attachments: attachments,
            readOnlyHint: false
        )
        if wasCanceledByUser { throw CancellationError() }

        let (healedReport, verifyRes) = try await runAutoVerifyAndSelfHeal(
            userPrompt: userPrompt,
            worker: cfg.worker,
            currentReport: workerReport,
            cfg: cfg
        )

        try await runReviewAndFixLoop(
            userPrompt: userPrompt,
            initialWorkerReport: healedReport,
            initialVerifyResult: verifyRes,
            cfg: cfg
        )
    }

    private func runReviewAndFixLoop(
        userPrompt: String,
        initialWorkerReport: String,
        initialVerifyResult: VerifyRunResult? = nil,
        cfg: CollabConfig
    ) async throws {
        var workerReport = initialWorkerReport
        var currentVerifyResult = initialVerifyResult
        let rounds = max(1, min(5, cfg.maxReviewRounds))

        for round in 1...rounds {
            if wasCanceledByUser { throw CancellationError() }

            let diff = await GitWorkspaceService.fetchUnifiedDiff(cwd: workingDirectory.path, maxChars: 42_000)
            let diffHint = diff.isEmpty ? "无 Git Diff，审查汇报内容" : "已自动捕获 \(diff.count) 字符 Git Diff"

            appendHandoffCard(
                from: cfg.worker,
                to: cfg.director,
                stageTitle: "送审第 \(round)/\(rounds) 轮",
                detail: "\(cfg.worker.shortName) 执行完毕（\(diffHint)），交由 \(cfg.director.shortName) 严格审查",
                verdict: .info
            )

            collabPhaseLabel = "审查中 (\(round)/\(rounds)) · \(cfg.director.shortName)"
            let reviewPrompt = CollabPrompts.reviewerDiffPrompt(
                userRequest: userPrompt,
                workerName: cfg.worker.displayName,
                workerSummary: workerReport,
                gitDiff: diff,
                round: round,
                maxRounds: rounds,
                verifyResult: currentVerifyResult,
                reviewStyle: cfg.reviewStyle
            )
            let reviewText = try await runAgentStep(
                choice: cfg.director,
                roleBadge: "首席审查官 · 第 \(round)/\(rounds) 轮",
                prompt: reviewPrompt,
                attachments: [],
                readOnlyHint: true,
                isFinalDeliverableCandidate: true
            )
            if wasCanceledByUser { throw CancellationError() }

            let verdict = CollabPrompts.parseVerdict(from: reviewText)
            if verdict == .approved {
                markLastAssistantAsCollabFinalResult()
                appendHandoffCard(
                    from: cfg.director,
                    to: cfg.worker,
                    stageTitle: "审查通过 (APPROVE)",
                    detail: "\(cfg.director.shortName) 验收通过，已生成最终交付结果！",
                    verdict: .approved
                )
                return
            }

            if !cfg.autoFixOnReject || round == rounds {
                markLastAssistantAsCollabFinalResult()
                appendHandoffCard(
                    from: cfg.director,
                    to: cfg.worker,
                    stageTitle: "已汇总审查意见 (REQUEST_CHANGES)",
                    detail: round == rounds ? "已达到最大审查轮次 (\(rounds))，最终结论已呈现" : "自动返工已关闭，可随时人工接管",
                    verdict: .changesRequested
                )
                return
            }

            appendHandoffCard(
                from: cfg.director,
                to: cfg.worker,
                stageTitle: "打回返工 → 第 \(round) 轮修复",
                detail: "\(cfg.director.shortName) 发现待修复项，已自动派回 \(cfg.worker.shortName) 修正",
                verdict: .changesRequested
            )

            collabPhaseLabel = "返工修复 (\(round)/\(rounds)) · \(cfg.worker.shortName)"
            let fixPrompt = CollabPrompts.workerFixPrompt(
                userRequest: userPrompt,
                reviewFeedback: reviewText,
                reviewerName: cfg.director.displayName,
                round: round
            )
            let fixedReport = try await runAgentStep(
                choice: cfg.worker,
                roleBadge: "主力开发 · 第 \(round) 轮修复",
                prompt: fixPrompt,
                attachments: [],
                readOnlyHint: false
            )
            let (reHealed, reVerify) = try await runAutoVerifyAndSelfHeal(
                userPrompt: userPrompt,
                worker: cfg.worker,
                currentReport: fixedReport,
                cfg: cfg
            )
            workerReport = reHealed
            currentVerifyResult = reVerify
        }
    }

    private func runDualDebateWorkflow(
        userPrompt: String,
        attachments: [ChatAttachment],
        cfg: CollabConfig
    ) async throws {
        collabPhaseLabel = "1/3 \(cfg.director.shortName) 提出观点并向 \(cfg.worker.shortName) 提问"
        let openingPrompt = CollabPrompts.dualDebateOpeningPrompt(
            userRequest: userPrompt,
            partnerName: cfg.worker.displayName
        )
        let answerA = try await runAgentStep(
            choice: cfg.director,
            roleBadge: "\(cfg.director.shortName) · 首轮观点与提问",
            prompt: openingPrompt,
            attachments: attachments,
            readOnlyHint: true
        )
        if wasCanceledByUser { throw CancellationError() }

        appendHandoffCard(
            from: cfg.director,
            to: cfg.worker,
            stageTitle: "向伙伴发问与挑刺",
            detail: "\(cfg.director.shortName) 抛出观点与追问，轮到 \(cfg.worker.shortName) 回应与反问",
            verdict: .info
        )

        collabPhaseLabel = "2/3 \(cfg.worker.shortName) 回应并反问 \(cfg.director.shortName)"
        let counterPrompt = CollabPrompts.dualDebateCounterPrompt(
            userRequest: userPrompt,
            partnerName: cfg.director.displayName,
            partnerOpening: answerA
        )
        let answerB = try await runAgentStep(
            choice: cfg.worker,
            roleBadge: "\(cfg.worker.shortName) · 回应与反问",
            prompt: counterPrompt,
            attachments: [],
            readOnlyHint: true
        )
        if wasCanceledByUser { throw CancellationError() }

        appendHandoffCard(
            from: cfg.worker,
            to: cfg.director,
            stageTitle: "达成共识 · 生成最终结果",
            detail: "两位小团子完成互相追问，由 \(cfg.director.shortName) 汇总最终结论交给你",
            verdict: .approved
        )

        collabPhaseLabel = "3/3 \(cfg.director.shortName) 汇总最终结论"
        let synthPrompt = CollabPrompts.dualDebateSynthesisPrompt(
            userRequest: userPrompt,
            agentAName: cfg.director.displayName,
            answerA: answerA,
            agentBName: cfg.worker.displayName,
            answerB: answerB
        )
        _ = try await runAgentStep(
            choice: cfg.director,
            roleBadge: "最终会诊结论",
            prompt: synthPrompt,
            attachments: [],
            readOnlyHint: true,
            isFinalDeliverableCandidate: true
        )
        markLastAssistantAsCollabFinalResult()
    }

    private func markLastAssistantAsCollabFinalResult() {
        if let idx = messages.lastIndex(where: { $0.role == .assistant }) {
            messages[idx].isCollabFinalResult = true
        }
    }

    /// One-click Cross-Review of any single assistant reply using another available engine.
    func crossReviewMessage(_ targetMessage: ChatMessage) {
        guard !isStreaming, targetMessage.role == .assistant, !targetMessage.text.isEmpty else { return }

        let sourceBrand = targetMessage.brandOverride ?? AIBrand.resolve(modelName: targetMessage.modelName)
        let reviewer: CollabAgentChoice
        if sourceBrand != .codex && codexStatus.isAvailable {
            reviewer = .codex
        } else if sourceBrand != .gemini && connectionState == .ready {
            reviewer = .agyGemini
        } else if sourceBrand != .claude && claudeCodeStatus.isAvailable {
            reviewer = .claudeCode
        } else if connectionState == .ready {
            reviewer = (sourceBrand == .gemini) ? .agyClaude : .agyGemini
        } else {
            liveStatusText = "没有其他可用引擎执行交叉审查"
            return
        }

        wasCanceledByUser = false
        isStreaming = true
        activeTurnStartedAt = Date().timeIntervalSince1970
        collabPhaseLabel = "交叉审查 · \(reviewer.shortName)"

        activeTurnTask?.cancel()
        activeTurnTask = Task { [weak self] in
            guard let self else { return }
            do {
                let diff = await GitWorkspaceService.fetchUnifiedDiff(cwd: self.workingDirectory.path, maxChars: 32_000)
                let prompt = CollabPrompts.crossReviewSingleTurnPrompt(
                    sourceAgentName: targetMessage.modelName.isEmpty ? sourceBrand.displayName : targetMessage.modelName,
                    sourceAnswer: targetMessage.text,
                    gitDiff: diff
                )
                self.appendHandoffCard(
                    fromLabel: targetMessage.modelName.isEmpty ? sourceBrand.displayName : targetMessage.modelName,
                    fromBrand: sourceBrand,
                    toLabel: reviewer.displayName,
                    toBrand: reviewer.brand,
                    stageTitle: "发起单轮交叉审查",
                    detail: "将上一轮回答与当前 Git Diff 交给 \(reviewer.shortName) 独立复核",
                    verdict: .info
                )
                _ = try await self.runAgentStep(
                    choice: reviewer,
                    roleBadge: "独立交叉审查 · \(reviewer.shortName)",
                    prompt: prompt,
                    attachments: [],
                    readOnlyHint: true
                )
                self.isStreaming = false
                self.collabPhaseLabel = ""
                self.liveStatusText = "交叉审查完成"
                self.activeTurnTask = nil
                self.saveActiveTabSnapshot()
            } catch is CancellationError {
                self.finalizeCollabCanceled()
            } catch {
                self.finalizeErrorTurn("交叉审查失败：\(error.localizedDescription)")
                self.collabPhaseLabel = ""
            }
        }
    }

    /// One-click Review Current Workspace Git Diff from Diff Inspector or `/review`.
    func reviewCurrentGitDiff() {
        guard !isStreaming else { return }
        showDiffInspector = false

        let reviewer: CollabAgentChoice
        if isAgentChoiceAvailable(collabConfig.director) {
            reviewer = collabConfig.director
        } else if codexStatus.isAvailable {
            reviewer = .codex
        } else if connectionState == .ready {
            reviewer = .agyGemini
        } else if claudeCodeStatus.isAvailable {
            reviewer = .claudeCode
        } else {
            liveStatusText = "没有可用的引擎执行代码审查"
            return
        }

        wasCanceledByUser = false
        isStreaming = true
        activeTurnStartedAt = Date().timeIntervalSince1970
        collabPhaseLabel = "Diff 审查 · \(reviewer.shortName)"

        activeTurnTask?.cancel()
        activeTurnTask = Task { [weak self] in
            guard let self else { return }
            let diff = await GitWorkspaceService.fetchUnifiedDiff(cwd: self.workingDirectory.path, maxChars: 48_000)
            guard !diff.isEmpty else {
                self.isStreaming = false
                self.collabPhaseLabel = ""
                self.liveStatusText = "当前工作区没有未提交的 Git 改动"
                return
            }

            self.messages.append(ChatMessage(
                role: .user,
                text: "请审查当前工作区（分支 `\(self.gitStatus.branchName)`，共 \(self.gitStatus.changes.count) 个改动文件）的 Git Diff，指出潜在 Bug、并发风险与改进建议。"
            ))

            do {
                let prompt = CollabPrompts.reviewerDiffPrompt(
                    userRequest: "审查当前工作区所有未提交改动，检查潜在 Bug、安全与并发隐患并给出优化建议。",
                    workerName: "当前工作区",
                    workerSummary: "分支：\(self.gitStatus.branchName)，改动文件数：\(self.gitStatus.changes.count)",
                    gitDiff: diff,
                    round: 1,
                    maxRounds: 1
                )
                _ = try await self.runAgentStep(
                    choice: reviewer,
                    roleBadge: "Diff 审查官 · \(reviewer.shortName)",
                    prompt: prompt,
                    attachments: [],
                    readOnlyHint: true
                )
                self.isStreaming = false
                self.collabPhaseLabel = ""
                self.liveStatusText = "Diff 审查完成"
                self.activeTurnTask = nil
                self.saveActiveTabSnapshot()
            } catch is CancellationError {
                self.finalizeCollabCanceled()
            } catch {
                self.finalizeErrorTurn("Diff 审查失败：\(error.localizedDescription)")
                self.collabPhaseLabel = ""
            }
        }
    }

    /// Executes a single streaming agent step for any `CollabAgentChoice` and returns its complete response text.
    private func runAgentStep(
        choice: CollabAgentChoice,
        roleBadge: String,
        prompt: String,
        attachments: [ChatAttachment],
        readOnlyHint: Bool,
        isFinalDeliverableCandidate: Bool = false
    ) async throws -> String {
        activeCollabSpeaker = choice
        activeCollabSpeechSnippet = "\(roleBadge)…"

        // Inject any live human-in-the-loop interjections queued while the previous blob was speaking!
        var effectivePrompt = prompt
        if !pendingInterjections.isEmpty {
            let notes = pendingInterjections.map { "- \($0)" }.joined(separator: "\n")
            pendingInterjections.removeAll()
            effectivePrompt += "\n\n---\n【⚠️ 用户中途插话补充要求（请务必优先响应并遵循）】\n\(notes)"
        }

        let msg = ChatMessage(
            role: .assistant,
            text: "",
            modelName: choice.displayName,
            agentRoleBadge: roleBadge,
            brandOverride: choice.brand,
            isCollabFinalResult: isFinalDeliverableCandidate,
            timestamp: Date(),
            isStreaming: true
        )
        messages.append(msg)
        activeAssistantMessageID = msg.id
        liveStatusText = "\(roleBadge) 执行中…"

        syncToNotchIsland(
            status: .running,
            focus: "\(collabPhaseLabel.isEmpty ? roleBadge : collabPhaseLabel)",
            lastTool: choice.shortName,
            lastError: "",
            alertKind: nil,
            alertTitle: nil,
            alertSubtitle: nil
        )

        switch choice.provider {
        case .agy:
            guard let sid = activeSessionId, connectionState == .ready else {
                throw ACPClientError.notRunning
            }
            let previousModel = modelOption?.currentValue
            let previousMode = modeOption?.currentValue

            if let modelOpt = modelOption {
                let wantClaude = (choice == .agyClaude)
                let preferredId = wantClaude ? preferredAgyClaudeModelId : preferredAgyGeminiModelId
                let matched = (!preferredId.isEmpty ? modelOpt.options.first(where: { $0.value == preferredId }) : nil)
                    ?? modelOpt.options.first(where: {
                        let b = AIBrand.resolve(modelName: $0.value)
                        return wantClaude ? (b == .claude) : (b == .gemini)
                    })
                if let matched, matched.value != modelOpt.currentValue {
                    if let updated = try? await acpClient.setConfigOption(sessionId: sid, configId: modelOpt.id, value: matched.value),
                       !updated.isEmpty {
                        self.configOptions = updated
                    }
                    if let idx = messages.firstIndex(where: { $0.id == msg.id }) {
                        messages[idx].modelName = matched.name
                    }
                }
            }
            if readOnlyHint, let modeOpt = modeOption,
               modeOpt.options.contains(where: { $0.value.lowercased() == "plan" }),
               modeOpt.currentValue.lowercased() != "plan" {
                if let updated = try? await acpClient.setConfigOption(sessionId: sid, configId: modeOpt.id, value: "plan"),
                   !updated.isEmpty {
                    self.configOptions = updated
                }
            }

            let restoreConfigs: () async -> Void = {
                if let prevMode = previousMode, let modeOpt = self.modeOption, modeOpt.currentValue != prevMode {
                    if let updated = try? await self.acpClient.setConfigOption(sessionId: sid, configId: modeOpt.id, value: prevMode),
                       !updated.isEmpty {
                        self.configOptions = updated
                    }
                }
                if let prevModel = previousModel, let modelOpt = self.modelOption, modelOpt.currentValue != prevModel {
                    if let updated = try? await self.acpClient.setConfigOption(sessionId: sid, configId: modelOpt.id, value: prevModel),
                       !updated.isEmpty {
                        self.configOptions = updated
                    }
                }
            }

            do {
                let res = try await acpClient.sendPrompt(sessionId: sid, text: effectivePrompt, attachments: attachments)
                flushBufferedDeltasNow()
                var captured = ""
                if let idx = messages.firstIndex(where: { $0.id == msg.id }) {
                    messages[idx].isStreaming = false
                    messages[idx].isThinkingActive = false
                    messages[idx].usage = res.usage
                    captured = messages[idx].text
                }
                activeAssistantMessageID = nil
                await restoreConfigs()
                return captured
            } catch {
                await restoreConfigs()
                throw error
            }

        case .codex, .claudeCode:
            let extRes = try await executeExternalEngine(
                provider: choice.provider,
                prompt: effectivePrompt,
                attachments: attachments,
                readOnlyHint: readOnlyHint
            )
            flushBufferedDeltasNow()
            if let idx = messages.firstIndex(where: { $0.id == msg.id }) {
                messages[idx].isStreaming = false
                messages[idx].isThinkingActive = false
                messages[idx].usage = extRes.usage
                if messages[idx].text.isEmpty && !extRes.finalText.isEmpty {
                    messages[idx].text = extRes.finalText
                }
            }
            activeAssistantMessageID = nil
            return extRes.finalText
        }
    }

    private func executeExternalEngine(
        provider: AgentProvider,
        prompt: String,
        attachments: [ChatAttachment],
        readOnlyHint: Bool
    ) async throws -> ExternalTurnResult {
        let onEvent: @Sendable (ExternalTurnEvent) -> Void = { [weak self] ev in
            Task { @MainActor [weak self] in
                self?.handleExternalEvent(provider: provider, event: ev)
            }
        }

        switch provider {
        case .codex:
            guard let bin = codexStatus.binaryPath else {
                throw ExternalCLIError.binaryNotFound("codex")
            }
            let sandboxMode = readOnlyHint ? "read-only" : (sandboxEnabled ? "workspace-write" : "danger-full-access")
            let res = try await codexClient.runTurn(
                binaryPath: bin,
                cwd: workingDirectory.path,
                prompt: prompt,
                resumeThreadId: activeCodexThreadId,
                model: selectedCodexModel,
                reasoningEffort: selectedCodexEffort,
                sandboxMode: sandboxMode,
                attachments: attachments,
                onEvent: onEvent
            )
            if let tid = res.sessionId, !tid.isEmpty {
                activeCodexThreadId = tid
            }
            return res

        case .claudeCode:
            guard let bin = claudeCodeStatus.binaryPath else {
                throw ExternalCLIError.binaryNotFound("claude")
            }
            let permMode = readOnlyHint ? "plan" : "acceptEdits"
            let res = try await claudeCodeClient.runTurn(
                binaryPath: bin,
                cwd: workingDirectory.path,
                prompt: prompt,
                resumeSessionId: activeClaudeSessionId,
                model: selectedClaudeCodeModel,
                permissionMode: permMode,
                attachments: attachments,
                onEvent: onEvent
            )
            if let sid = res.sessionId, !sid.isEmpty {
                activeClaudeSessionId = sid
            }
            return res

        case .agy:
            throw ExternalCLIError.executionFailed("Internal routing error")
        }
    }

    private func handleExternalEvent(provider: AgentProvider, event: ExternalTurnEvent) {
        switch event {
        case .sessionEstablished(let id):
            if provider == .codex { activeCodexThreadId = id }
            if provider == .claudeCode { activeClaudeSessionId = id }

        case .thoughtDelta(let text):
            bufferedThoughtDelta += text
            scheduleDeltaFlush()

        case .textDelta(let text):
            bufferedMessageDelta += text
            scheduleDeltaFlush()

        case .toolCall(let item):
            flushBufferedDeltasNow()
            upsertToolCall(item, isReplay: false)

        case .fileChanged(let path, let isCreated):
            guard let msgID = activeAssistantMessageID,
                  let idx = messages.firstIndex(where: { $0.id == msgID }) else { return }
            if let existingIdx = messages[idx].changedFiles.firstIndex(where: { $0.path == path }) {
                messages[idx].changedFiles[existingIdx].editCount += 1
            } else {
                messages[idx].changedFiles.append(ChangedFileRecord(path: path, editCount: 1, isCreated: isCreated))
            }

        case .statusHint(let hint):
            liveStatusText = hint
        }
    }

    private func appendHandoffCard(
        from: CollabAgentChoice,
        to: CollabAgentChoice,
        stageTitle: String,
        detail: String,
        verdict: ReviewVerdict?
    ) {
        appendHandoffCard(
            fromLabel: from.shortName,
            fromBrand: from.brand,
            toLabel: to.shortName,
            toBrand: to.brand,
            stageTitle: stageTitle,
            detail: detail,
            verdict: verdict
        )
    }

    private func appendHandoffCard(
        fromLabel: String,
        fromBrand: AIBrand,
        toLabel: String,
        toBrand: AIBrand,
        stageTitle: String,
        detail: String,
        verdict: ReviewVerdict?
    ) {
        let info = AgentHandoffInfo(
            fromLabel: fromLabel,
            fromBrand: fromBrand,
            toLabel: toLabel,
            toBrand: toBrand,
            stageTitle: stageTitle,
            detail: detail,
            verdict: verdict
        )
        messages.append(ChatMessage(role: .handoff, text: detail, handoff: info))
    }

    private func finalizeCollabSuccess(userPrompt: String, cfg: CollabConfig) {
        flushBufferedDeltasNow()
        isStreaming = false
        pendingPermission = nil
        activeTurnTask = nil
        activeAssistantMessageID = nil
        wasCanceledByUser = false
        collabPhaseLabel = ""
        activeCollabSpeaker = nil
        activeCollabSpeechSnippet = ""
        collabJustCompleted = true
        liveStatusText = ""
        saveActiveTabSnapshot()

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4.5))
            if self?.isStreaming == false {
                self?.collabJustCompleted = false
            }
        }

        syncToNotchIsland(
            status: .completed,
            focus: "多引擎联动已完成（\(cfg.director.shortName) ⇄ \(cfg.worker.shortName)）",
            lastTool: "",
            lastError: "",
            alertKind: .success,
            alertTitle: "AGYSpark 联动任务完成",
            alertSubtitle: String(userPrompt.replacingOccurrences(of: "\n", with: " ").prefix(72))
        )
        Task {
            await refreshSessionsList()
            refreshUsageInBackground()
        }
    }

    private func finalizeCollabCanceled() {
        flushBufferedDeltasNow()
        isStreaming = false
        pendingPermission = nil
        activeTurnTask = nil
        wasCanceledByUser = false
        collabPhaseLabel = ""
        activeCollabSpeaker = nil
        activeCollabSpeechSnippet = ""
        collabJustCompleted = false
        liveStatusText = "联动已停止"
        if let msgID = activeAssistantMessageID,
           let idx = messages.firstIndex(where: { $0.id == msgID }) {
            messages[idx].isStreaming = false
            messages[idx].isThinkingActive = false
            if messages[idx].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                messages[idx].text = "（已手动停止）"
            }
        }
        activeAssistantMessageID = nil
        saveActiveTabSnapshot()
    }

    /// Expands `@git-diff` tokens inline if the user inserted it from the `@` mention palette.
    private func expandSpecialMentions(in rawPrompt: String) async -> String {
        guard rawPrompt.contains("@git-diff") else { return rawPrompt }
        let diff = await GitWorkspaceService.fetchUnifiedDiff(cwd: workingDirectory.path, maxChars: 36_000)
        let block = diff.isEmpty
            ? "\n[当前工作区无未提交 Git Diff]"
            : "\n\n[当前工作区 Git Diff]\n```diff\n\(diff)\n```"
        return rawPrompt.replacingOccurrences(of: "@git-diff", with: block)
    }

    private func cancelPendingPermissionIfNeeded() {
        guard let req = pendingPermission else { return }
        pendingPermission = nil
        Task {
            await acpClient.cancelPermission(requestID: req.requestID)
        }
    }

    func stopGeneration() {
        guard isStreaming else { return }
        wasCanceledByUser = true
        let cancelingGen = activeTurnGeneration
        cancelPendingPermissionIfNeeded()
        liveStatusText = "正在停止…"

        if let sid = activeSessionId {
            Task { await acpClient.cancelTurn(sessionId: sid) }
        }
        Task { await codexClient.cancelCurrentRun() }
        Task { await claudeCodeClient.cancelCurrentRun() }

        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard let self,
                  self.activeTurnGeneration == cancelingGen,
                  self.isStreaming,
                  self.wasCanceledByUser else { return }
            self.activeTurnTask?.cancel()
            self.finalizeCanceledTurn()
        }
    }

    func respondToPermission(option: ACPPermissionOption) {
        guard let req = pendingPermission else { return }
        pendingPermission = nil
        liveStatusText = option.isAllow ? "已授权，继续执行…" : "已拒绝该操作"
        Task {
            await acpClient.respondPermission(requestID: req.requestID, optionId: option.optionId)
        }
        syncToNotchIsland(
            status: .running,
            focus: liveStatusText,
            lastTool: req.toolName,
            lastError: "",
            alertKind: nil,
            alertTitle: nil,
            alertSubtitle: nil
        )
    }

    // MARK: - Attachments & Clipboard

    func addAttachments(urls: [URL]) {
        for url in urls {
            let standardized = url.standardizedFileURL
            guard FileManager.default.fileExists(atPath: standardized.path) else { continue }
            if !attachments.contains(where: { $0.url == standardized }) {
                attachments.append(ChatAttachment(url: standardized))
            }
        }
    }

    func pickAttachments() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.directoryURL = workingDirectory
        panel.prompt = "添加附件"
        if panel.runModal() == .OK {
            addAttachments(urls: panel.urls)
        }
    }

    func removeAttachment(_ id: UUID) {
        attachments.removeAll { $0.id == id }
    }

    func attachPastedImage(_ image: NSImage) {
        guard let tiff = image.tiffRepresentation else { return }
        Task.detached(priority: .userInitiated) { [weak self] in
            guard let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else {
                return
            }
            guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
                return
            }
            let cacheDir = caches.appendingPathComponent("AGYSpark/PastedImages", isDirectory: true)
            try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
            let token = String(UUID().uuidString.prefix(8))
            let fileURL = cacheDir.appendingPathComponent("clipboard-\(Int(Date().timeIntervalSince1970))-\(token).png")
            do {
                try png.write(to: fileURL)
                await MainActor.run {
                    self?.addAttachments(urls: [fileURL])
                }
            } catch {}
        }
    }

    private static func pruneOldPastedImages() {
        DispatchQueue.global(qos: .background).async {
            let fm = FileManager.default
            guard let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first else { return }
            let dir = caches.appendingPathComponent("AGYSpark/PastedImages", isDirectory: true)
            guard let files = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else { return }
            let cutoff = Date().addingTimeInterval(-7 * 24 * 3600)
            for file in files {
                if let mod = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
                   mod < cutoff {
                    try? fm.removeItem(at: file)
                }
            }
        }
    }

    // MARK: - Slash Command Actions

    func triggerSlashCommandPalette() {
        guard isComposerReady else { return }
        if !draftText.hasPrefix("/") {
            draftText = "/"
        }
        focusSlashTrigger += 1
    }

    func cycleModel() {
        switch activeProvider {
        case .agy:
            guard let opt = modelOption, !opt.options.isEmpty else { return }
            let idx = opt.options.firstIndex(where: { $0.value == opt.currentValue }) ?? -1
            let next = opt.options[(idx + 1) % opt.options.count]
            updateConfigOption(configId: opt.id, value: next.value)
            liveStatusText = "已切换模型：\(next.name)"
        case .codex:
            let choices = Self.codexModelChoices
            let idx = choices.firstIndex(where: { $0.value == selectedCodexModel }) ?? -1
            let next = choices[(idx + 1) % choices.count]
            selectedCodexModel = next.value
            liveStatusText = "已切换 Codex 模型：\(next.name)"
        case .claudeCode:
            let choices = Self.claudeCodeModelChoices
            let idx = choices.firstIndex(where: { $0.value == selectedClaudeCodeModel }) ?? -1
            let next = choices[(idx + 1) % choices.count]
            selectedClaudeCodeModel = next.value
            liveStatusText = "已切换 Claude Code 模型：\(next.name)"
        }
    }

    func togglePlanMode() {
        guard let opt = modeOption, !opt.options.isEmpty else { return }
        if opt.currentValue.lowercased() == "plan" {
            let fallback = opt.options.first(where: { $0.value.lowercased() == "auto" })?.value
                ?? opt.options.first(where: { $0.value.lowercased() != "plan" })?.value
                ?? "default"
            updateConfigOption(configId: opt.id, value: fallback)
            liveStatusText = "已退出规划模式"
        } else if opt.options.contains(where: { $0.value.lowercased() == "plan" }) {
            updateConfigOption(configId: opt.id, value: "plan")
            liveStatusText = "已切换至规划模式 (Plan)"
        }
    }

    func cycleEffort() {
        guard let opt = thoughtLevelOption, !opt.options.isEmpty else { return }
        let idx = opt.options.firstIndex(where: { $0.value == opt.currentValue }) ?? -1
        let next = opt.options[(idx + 1) % opt.options.count]
        updateConfigOption(configId: opt.id, value: next.value)
        liveStatusText = "已切换思考深度：\(next.name)"
    }

    func toggleNotchIslandSync() {
        notchSyncEnabled.toggle()
        liveStatusText = notchSyncEnabled ? "已开启 NotchIsland 刘海联动" : "已关闭 NotchIsland 刘海联动"
    }

    // MARK: - URL Scheme (`agyspark://` & `agydesk://`)

    func handleIncomingURL(_ url: URL) {
        let scheme = url.scheme?.lowercased() ?? ""
        guard scheme == "agyspark" || scheme == "agydesk" else { return }

        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.canBecomeKey }) {
            window.makeKeyAndOrderFront(nil)
        }

        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let queryItems = components?.queryItems ?? []
        func query(_ name: String) -> String? {
            queryItems.first(where: { $0.name == name })?.value
        }

        let host = url.host?.lowercased() ?? ""
        if let cwd = query("cwd"), !cwd.isEmpty {
            let dirURL = URL(fileURLWithPath: cwd).standardizedFileURL
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: dirURL.path, isDirectory: &isDir), isDir.boolValue {
                if dirURL != workingDirectory.standardizedFileURL {
                    selectWorkingDirectory(dirURL)
                }
            }
        }

        if host == "open", let sid = query("session"), !sid.isEmpty {
            if connectionState == .ready {
                if let existing = sessions.first(where: { $0.sessionId == sid }) {
                    selectSession(existing)
                } else {
                    Task { try? await openExistingSession(sessionId: sid, cwd: workingDirectory.path) }
                }
            } else {
                pendingOpenSessionId = sid
            }
        } else if host == "new" {
            if connectionState == .ready {
                startNewConversation()
            }
        } else if host == "config" {
            applyIncomingConfigParams(model: query("model"), effort: query("effort"), mode: query("mode"))
        } else if host == "ask", let prompt = query("text"), !prompt.isEmpty {
            applyIncomingConfigParams(model: query("model"), effort: query("effort"), mode: query("mode"))
            // Security: never auto-execute untrusted external URL prompts without explicit user confirmation
            if isComposerReady {
                draftText = prompt
                liveStatusText = "已从外部链接填入提示词，按回车确认发送"
            } else {
                pendingAutoAskPrompt = prompt
            }
        }
    }

    private func applyIncomingConfigParams(model: String?, effort: String?, mode: String?) {
        if let model, !model.isEmpty, let opt = modelOption,
           opt.options.contains(where: { $0.value == model }),
           opt.currentValue != model {
            updateConfigOption(configId: opt.id, value: model)
        }
        if let effort, !effort.isEmpty, let opt = thoughtLevelOption,
           opt.options.contains(where: { $0.value == effort }),
           opt.currentValue != effort {
            updateConfigOption(configId: opt.id, value: effort)
        }
        if let mode, !mode.isEmpty, let opt = modeOption,
           opt.options.contains(where: { $0.value == mode }),
           opt.currentValue != mode {
            updateConfigOption(configId: opt.id, value: mode)
        }
    }

    // MARK: - Read-Only Usage Check (0 tokens)

    func refreshUsageInBackground() {
        guard !isRefreshingUsage, let agyPath = agyBinaryPath else { return }
        isRefreshingUsage = true
        Task {
            defer { self.isRefreshingUsage = false }
            if let report = await AgyCLIService.fetchUsage(agyPath: agyPath) {
                self.usageReport = report
            }
        }
    }

    // MARK: - ACP Event Handling

    private func handleACPEvent(_ event: ACPStreamEvent) {
        switch event {
        case .userMessageChunk(let sessionId, let text, let isReplay):
            guard sessionId == activeSessionId, isReplay else { return }
            if let last = messages.last, last.role == .user {
                messages[messages.count - 1].text += text
            } else {
                messages.append(ChatMessage(role: .user, text: text))
            }

        case .agentThoughtChunk(let sessionId, let text, let isReplay):
            guard sessionId == activeSessionId else { return }
            if isReplay {
                appendReplayThought(text)
            } else {
                bufferedThoughtDelta += text
                scheduleDeltaFlush()
            }

        case .agentMessageChunk(let sessionId, let text, let isReplay):
            guard sessionId == activeSessionId else { return }
            if isReplay {
                appendReplayAssistantText(text)
            } else {
                bufferedMessageDelta += text
                scheduleDeltaFlush()
            }

        case .toolCall(let sessionId, let item, let isReplay):
            guard sessionId == activeSessionId else { return }
            if !isReplay {
                flushBufferedDeltasNow()
            }
            upsertToolCall(item, isReplay: isReplay)

        case .toolCallUpdate(let sessionId, let item, let isReplay):
            guard sessionId == activeSessionId else { return }
            if !isReplay {
                flushBufferedDeltasNow()
            }
            upsertToolCall(item, isReplay: isReplay)

        case .configOptionsUpdated(let sessionId, let options):
            guard sessionId == activeSessionId else { return }
            self.configOptions = options

        case .usageUpdated(let sessionId, let usage):
            guard sessionId == activeSessionId else { return }
            self.contextUsage = usage

        case .availableCommandsUpdated(let sessionId, let commands):
            guard sessionId == activeSessionId else { return }
            self.availableCommands = commands

        case .sessionInfoUpdated(let sessionId, let title):
            if let idx = sessions.firstIndex(where: { $0.sessionId == sessionId }) {
                sessions[idx].title = title
                sessions[idx].updatedAt = Date()
            } else {
                sessions.insert(
                    ACPSessionSummary(sessionId: sessionId, cwd: workingDirectory.path, title: title, updatedAt: Date()),
                    at: 0
                )
            }
            syncCurrentTabMeta()

        case .permissionRequested(let req):
            guard req.sessionId.isEmpty || req.sessionId == activeSessionId else { return }
            flushBufferedDeltasNow()
            pendingPermission = req
            liveStatusText = "等待你的权限确认…"
            syncToNotchIsland(
                status: .needsApproval,
                focus: req.summary,
                lastTool: req.toolName,
                lastError: "",
                alertKind: .approval,
                alertTitle: "AGYSpark 等待你的授权",
                alertSubtitle: req.summary
            )

        case .processExited(let status, let stderrTail):
            flushBufferedDeltasNow()
            if isStreaming && activeProvider == .agy && !collabConfig.isEnabled {
                finalizeErrorTurn("AGYSpark 引擎意外退出 (exit \(status))")
            }
            let detail = stderrTail.trimmingCharacters(in: .whitespacesAndNewlines)
            connectionState = .error(detail.isEmpty ? "AGYSpark 引擎已断开（退出码 \(status)）" : String(detail.prefix(200)))
        }
    }

    private func scheduleDeltaFlush() {
        guard flushTask == nil else { return }
        flushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(20))
            self?.flushBufferedDeltasNow()
        }
    }

    private func clearBufferedDeltas() {
        flushTask?.cancel()
        flushTask = nil
        bufferedMessageDelta = ""
        bufferedThoughtDelta = ""
    }

    private func flushBufferedDeltasNow() {
        flushTask?.cancel()
        flushTask = nil

        guard !bufferedThoughtDelta.isEmpty || !bufferedMessageDelta.isEmpty else { return }
        guard let msgID = activeAssistantMessageID,
              let idx = messages.firstIndex(where: { $0.id == msgID }) else {
            bufferedThoughtDelta = ""
            bufferedMessageDelta = ""
            return
        }

        if !bufferedThoughtDelta.isEmpty {
            if messages[idx].thinkingStartedAt == nil {
                messages[idx].thinkingStartedAt = Date()
            }
            messages[idx].thinking += bufferedThoughtDelta
            messages[idx].isThinkingActive = true
            bufferedThoughtDelta = ""
            liveStatusText = collabPhaseLabel.isEmpty ? "深度思考中…" : "\(collabPhaseLabel) · 思考中…"
        }

        if !bufferedMessageDelta.isEmpty {
            if messages[idx].isThinkingActive {
                messages[idx].isThinkingActive = false
                if let start = messages[idx].thinkingStartedAt, messages[idx].thinkingDuration == nil {
                    messages[idx].thinkingDuration = max(0.1, Date().timeIntervalSince(start))
                }
            }
            messages[idx].text += bufferedMessageDelta
            bufferedMessageDelta = ""
            liveStatusText = collabPhaseLabel.isEmpty ? "正在生成回复…" : "\(collabPhaseLabel) · 输出中…"

            let rawTail = String(messages[idx].text.suffix(200))
            let snippet = rawTail
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !snippet.isEmpty {
                let tail = snippet.count > 72 ? "…" + String(snippet.suffix(70)) : snippet
                if collabConfig.isEnabled {
                    let cuteTail = snippet.count > 42 ? "…" + String(snippet.suffix(40)) : snippet
                    activeCollabSpeechSnippet = cuteTail
                }
                syncToNotchIsland(
                    status: .running,
                    focus: tail,
                    lastTool: "",
                    lastError: "",
                    alertKind: nil,
                    alertTitle: nil,
                    alertSubtitle: nil
                )
            }
        }
    }

    private func appendReplayThought(_ text: String) {
        if let last = messages.last, last.role == .assistant {
            messages[messages.count - 1].thinking += text
        } else {
            messages.append(ChatMessage(role: .assistant, text: "", thinking: text, modelName: currentModelDisplayName))
        }
    }

    private func appendReplayAssistantText(_ text: String) {
        if let last = messages.last, last.role == .assistant {
            messages[messages.count - 1].text += text
        } else {
            messages.append(ChatMessage(role: .assistant, text: text, modelName: currentModelDisplayName))
        }
    }

    private func upsertToolCall(_ item: ACPToolCallItem, isReplay: Bool) {
        let targetIndex: Int
        if !isReplay, let msgID = activeAssistantMessageID,
           let idx = messages.firstIndex(where: { $0.id == msgID }) {
            targetIndex = idx
        } else if let last = messages.last, last.role == .assistant {
            targetIndex = messages.count - 1
        } else {
            messages.append(ChatMessage(role: .assistant, text: "", modelName: currentModelDisplayName, isStreaming: !isReplay))
            targetIndex = messages.count - 1
        }

        if !isReplay && messages[targetIndex].isThinkingActive {
            messages[targetIndex].isThinkingActive = false
            if let start = messages[targetIndex].thinkingStartedAt, messages[targetIndex].thinkingDuration == nil {
                messages[targetIndex].thinkingDuration = max(0.1, Date().timeIntervalSince(start))
            }
        }

        if let existingIdx = messages[targetIndex].toolCalls.firstIndex(where: { $0.id == item.id }) {
            var merged = messages[targetIndex].toolCalls[existingIdx]
            if !item.name.isEmpty { merged.name = item.name }
            if !item.kind.isEmpty { merged.kind = item.kind }
            if !item.title.isEmpty { merged.title = item.title }
            if !item.detail.isEmpty { merged.detail = item.detail }
            if !item.rawArguments.isEmpty { merged.rawArguments = item.rawArguments }
            if !item.outputSummary.isEmpty { merged.outputSummary = item.outputSummary }
            merged.status = item.status
            if item.isMutatingFile { merged.isMutatingFile = true }
            if item.isCreatingFile { merged.isCreatingFile = true }
            for p in item.filePaths where !merged.filePaths.contains(p) {
                merged.filePaths.append(p)
            }
            if item.endedAt != nil { merged.endedAt = item.endedAt }
            messages[targetIndex].toolCalls[existingIdx] = merged
        } else {
            messages[targetIndex].toolCalls.append(item)
        }

        let latestTool = messages[targetIndex].toolCalls.first(where: { $0.id == item.id }) ?? item
        if latestTool.isMutatingFile && !latestTool.filePaths.isEmpty {
            let toolCountKey = "\(messages[targetIndex].id.uuidString):\(latestTool.id)"
            let isNewMutation = countedFileToolIDs.insert(toolCountKey).inserted
            for path in latestTool.filePaths {
                if let fileIdx = messages[targetIndex].changedFiles.firstIndex(where: { $0.path == path }) {
                    if isNewMutation {
                        messages[targetIndex].changedFiles[fileIdx].editCount += 1
                    }
                } else {
                    messages[targetIndex].changedFiles.append(
                        ChangedFileRecord(path: path, editCount: 1, isCreated: latestTool.isCreatingFile)
                    )
                }
            }
        }

        if !isReplay {
            liveStatusText = "执行中：\(latestTool.compactLabel)"
            if collabConfig.isEnabled {
                activeCollabSpeechSnippet = latestTool.compactLabel
            }
            syncToNotchIsland(
                status: .running,
                focus: latestTool.compactLabel,
                lastTool: latestTool.compactLabel,
                lastError: "",
                alertKind: nil,
                alertTitle: nil,
                alertSubtitle: nil
            )
        }
    }

    private func finishTurn(result: ACPPromptResult, userPrompt: String) {
        flushBufferedDeltasNow()
        isStreaming = false
        pendingPermission = nil
        activeTurnTask = nil

        if let msgID = activeAssistantMessageID,
           let idx = messages.firstIndex(where: { $0.id == msgID }) {
            messages[idx].isStreaming = false
            messages[idx].isThinkingActive = false
            if let start = messages[idx].thinkingStartedAt, messages[idx].thinkingDuration == nil {
                messages[idx].thinkingDuration = max(0.1, Date().timeIntervalSince(start))
            }
            messages[idx].usage = result.usage
            if result.stopReason == "cancelled" && messages[idx].text.isEmpty {
                messages[idx].text = "（已停止生成）"
            }
        }
        activeAssistantMessageID = nil
        saveActiveTabSnapshot()

        let isCancelled = wasCanceledByUser || result.stopReason == "cancelled"
        wasCanceledByUser = false

        if isCancelled {
            liveStatusText = "已停止"
            syncToNotchIsland(
                status: .canceled,
                focus: "已手动停止",
                lastTool: "",
                lastError: "",
                alertKind: nil,
                alertTitle: nil,
                alertSubtitle: nil
            )
        } else {
            liveStatusText = ""
            syncToNotchIsland(
                status: .completed,
                focus: "任务已完成",
                lastTool: "",
                lastError: "",
                alertKind: .success,
                alertTitle: "AGYSpark 回复完成",
                alertSubtitle: String(userPrompt.replacingOccurrences(of: "\n", with: " ").prefix(72))
            )
            Task {
                await refreshSessionsList()
                refreshUsageInBackground()
            }
        }
    }

    private func finalizeCanceledTurn() {
        flushBufferedDeltasNow()
        isStreaming = false
        pendingPermission = nil
        activeTurnTask = nil
        wasCanceledByUser = false
        collabPhaseLabel = ""
        liveStatusText = "已停止"

        if let msgID = activeAssistantMessageID,
           let idx = messages.firstIndex(where: { $0.id == msgID }) {
            messages[idx].isStreaming = false
            messages[idx].isThinkingActive = false
            if messages[idx].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                messages[idx].text = "（已手动停止）"
            }
        }
        activeAssistantMessageID = nil
        saveActiveTabSnapshot()

        syncToNotchIsland(
            status: .canceled,
            focus: "任务已取消",
            lastTool: "",
            lastError: "",
            alertKind: nil,
            alertTitle: nil,
            alertSubtitle: nil
        )
    }

    private func finalizeErrorTurn(_ errorText: String) {
        flushBufferedDeltasNow()
        isStreaming = false
        pendingPermission = nil
        activeTurnTask = nil
        wasCanceledByUser = false
        collabPhaseLabel = ""
        liveStatusText = "执行出错"

        if let msgID = activeAssistantMessageID,
           let idx = messages.firstIndex(where: { $0.id == msgID }) {
            messages[idx].isStreaming = false
            messages[idx].isThinkingActive = false
            if messages[idx].text.isEmpty {
                messages[idx] = ChatMessage(id: msgID, role: .error, text: errorText)
            } else {
                messages.append(ChatMessage(role: .error, text: errorText))
            }
        } else {
            messages.append(ChatMessage(role: .error, text: errorText))
        }
        activeAssistantMessageID = nil
        saveActiveTabSnapshot()

        syncToNotchIsland(
            status: .error,
            focus: errorText,
            lastTool: "",
            lastError: errorText,
            alertKind: .error,
            alertTitle: "AGYSpark 执行失败",
            alertSubtitle: String(errorText.prefix(76))
        )
    }

    private func currentTurnChangedFilesDTO() -> [NotchIslandBridge.ChangedFileDTO] {
        let latestFiles = messages.last(where: { $0.role == .assistant && !$0.changedFiles.isEmpty })?.changedFiles ?? []
        return latestFiles.prefix(20).map {
            NotchIslandBridge.ChangedFileDTO(path: $0.path, editCount: $0.editCount, isCreated: $0.isCreated)
        }
    }

    private func syncToNotchIsland(
        status: NotchIslandBridge.SessionState,
        focus: String,
        lastTool: String,
        lastError: String,
        alertKind: NotchIslandBridge.AlertKind?,
        alertTitle: String?,
        alertSubtitle: String?
    ) {
        let sid = activeSessionId ?? activeCodexThreadId ?? activeClaudeSessionId ?? activeTabId.uuidString
        guard notchSyncEnabled, !sid.isEmpty else { return }
        let changedFiles = currentTurnChangedFilesDTO()
        let payload = NotchIslandBridge.SyncPayload(
            sessionId: sid,
            workspace: currentWorkspaceDisplayName,
            cwd: workingDirectory.path,
            model: currentModelValue,
            thoughtLevel: thoughtLevelOption?.currentValue ?? "",
            executionMode: collabConfig.isEnabled ? "collab:\(collabConfig.mode.rawValue)" : (modeOption?.currentValue ?? ""),
            sandboxEnabled: sandboxEnabled,
            contextUsed: contextUsage?.used ?? 0,
            contextSize: contextUsage?.size ?? 0,
            changedFiles: changedFiles,
            title: activeSessionTitle,
            status: status,
            focus: focus,
            lastTool: lastTool,
            lastError: lastError,
            startedAt: activeTurnStartedAt,
            alertKind: alertKind,
            alertTitle: alertTitle,
            alertSubtitle: alertSubtitle
        )
        Task {
            await notchBridge.sync(payload)
        }
    }

    private static let shortTimeFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm:ss"
        return fmt
    }()

    private static func shortTimeString(_ date: Date) -> String {
        shortTimeFormatter.string(from: date)
    }
}
