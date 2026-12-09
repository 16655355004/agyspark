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

@MainActor
final class AppState: ObservableObject {
    // MARK: - Environment & Connection
    @Published private(set) var agyBinaryPath: String?
    @Published private(set) var agyVersion: String = ""
    @Published private(set) var connectionState: EngineConnectionState = .checking
    @Published private(set) var tierName: String?
    @Published private(set) var isInstallingCli: Bool = false
    @Published private(set) var installProgressText: String = ""
    @Published private(set) var installErrorMessage: String?

    // MARK: - Workspace & Sessions
    @Published var workingDirectory: URL
    @Published private(set) var recentWorkspaces: [URL] = []
    @Published private(set) var sessions: [ACPSessionSummary] = []
    @Published private(set) var activeSessionId: String?
    @Published private(set) var isLoadingSessions: Bool = false
    @Published private(set) var isSwitchingSession: Bool = false
    @Published var sidebarSearchText: String = ""

    // MARK: - ACP Controls (Model / Thinking Depth / Mode / Sandbox)
    @Published private(set) var configOptions: [ACPConfigOption] = []
    @Published private(set) var availableModels: [ACPModelEntry] = []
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

    // MARK: - NotchIsland Bridge
    @Published var notchSyncEnabled: Bool {
        didSet {
            UserDefaults.standard.set(notchSyncEnabled, forKey: notchSyncKey)
            Task { await notchBridge.setEnabled(notchSyncEnabled) }
        }
    }
    @Published private(set) var isNotchIslandDetected: Bool = false

    // MARK: - Private Services & Stream Coalescing
    private let acpClient = ACPClient()
    private let notchBridge = NotchIslandBridge()

    private var activeAssistantMessageID: UUID?
    private var activeTurnTask: Task<Void, Never>?
    private var activeTurnStartedAt: TimeInterval = Date().timeIntervalSince1970
    private var wasCanceledByUser = false

    // Coalesce high-frequency streaming text/thought chunks (~20ms) for 120Hz fluidity
    private var bufferedMessageDelta: String = ""
    private var bufferedThoughtDelta: String = ""
    private var flushTask: Task<Void, Never>?
    private var pendingAutoAskPrompt: String?
    private var pendingAutoAskShouldSend: Bool = false
    private var pendingOpenSessionId: String?
    private var lastHandledURLString: String?
    private var lastHandledURLDate: Date = .distantPast
    private var hasBootstrapped = false

    private let recentWorkspacesKey = "com.dwh.AgyDesk.recentWorkspaces"
    private let sandboxKey = "com.dwh.AgyDesk.sandboxEnabled"
    private let notchSyncKey = "com.dwh.AgyDesk.notchSyncEnabled"

    init() {
        self.workingDirectory = URL(fileURLWithPath: NSHomeDirectory())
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
        loadRecentWorkspaces()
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
        if let opt = modelOption,
           let match = opt.options.first(where: { $0.value == opt.currentValue }) {
            return match.name
        }
        return modelOption?.currentValue ?? "Gemini"
    }

    var currentModelValue: String {
        modelOption?.currentValue ?? "gemini"
    }

    var currentBrand: AIBrand {
        AIBrand.resolve(modelName: currentModelValue)
    }

    var currentWorkspaceDisplayName: String {
        let home = NSHomeDirectory()
        if workingDirectory.path == home { return "~" }
        return workingDirectory.lastPathComponent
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
        Task {
            await notchBridge.setEnabled(notchSyncEnabled)
            self.isNotchIslandDetected = await notchBridge.isNotchIslandDetected
            await connectAndInitialize(restoreSessionId: nil)
        }
    }

    func shutdownSync() {
        activeTurnTask?.cancel()
        flushTask?.cancel()
        ProcessSupervisor.shared.terminateAllSync()
    }

    func reconnect() {
        Task {
            await connectAndInitialize(restoreSessionId: activeSessionId)
        }
    }

    private func connectAndInitialize(restoreSessionId: String?) async {
        connectionState = .checking
        liveStatusText = "正在检测运行环境…"
        guard let agyPath = AgyCLIService.locateAgyCli() else {
            agyBinaryPath = nil
            liveStatusText = ""
            connectionState = .missingCli
            return
        }
        agyBinaryPath = agyPath
        connectionState = .connecting
        liveStatusText = "正在启动 AGYSpark 引擎…"

        // Run version check in parallel so it never blocks engine startup
        Task { [weak self] in
            if let ver = await AgyCLIService.checkVersion(agyPath: agyPath) {
                self?.agyVersion = ver
            }
        }

        await acpClient.setEventHandler { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleACPEvent(event)
            }
        }

        do {
            // Fast-fail first attempt (6s) if cold daemon stalls, then immediately retry (15s)
            do {
                _ = try await acpClient.start(agyPath: agyPath, sandbox: sandboxEnabled, initTimeoutSeconds: 6)
            } catch {
                liveStatusText = "正在快速重连 AGYSpark 引擎…"
                try? await Task.sleep(for: .milliseconds(180))
                _ = try await acpClient.start(agyPath: agyPath, sandbox: sandboxEnabled, initTimeoutSeconds: 15)
            }

            // Load session history & quota in background so chat becomes ready immediately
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
                let shouldSend = pendingAutoAskShouldSend
                pendingAutoAskPrompt = nil
                pendingAutoAskShouldSend = false
                draftText = pendingPrompt
                if shouldSend && !isStreaming {
                    sendCurrentDraft()
                }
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

        // If current session has no messages yet, re-create cleanly in the newly picked workspace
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
            let jisooURL = URL(fileURLWithPath: "/Users/dwh/jisoo")
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: jisooURL.path, isDirectory: &isDir), isDir.boolValue {
                workingDirectory = jisooURL
                recentWorkspaces = [jisooURL]
            }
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
        guard connectionState == .ready else { return }
        if isStreaming {
            stopGeneration()
        }
        Task {
            do {
                try await createFreshSession(cwd: workingDirectory.path)
            } catch {
                liveStatusText = "新建对话失败：\(error.localizedDescription)"
            }
        }
    }

    func selectSession(_ summary: ACPSessionSummary) {
        guard connectionState == .ready, summary.sessionId != activeSessionId else { return }
        if isStreaming {
            stopGeneration()
        }
        Task {
            do {
                let targetCwd: String
                var isDir: ObjCBool = false
                if !summary.cwd.isEmpty,
                   FileManager.default.fileExists(atPath: summary.cwd, isDirectory: &isDir),
                   isDir.boolValue {
                    targetCwd = summary.cwd
                    selectWorkingDirectorySilently(URL(fileURLWithPath: summary.cwd))
                } else {
                    targetCwd = workingDirectory.path
                }
                try await openExistingSession(sessionId: summary.sessionId, cwd: targetCwd)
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

    private func createFreshSession(cwd: String) async throws {
        isSwitchingSession = true
        defer { isSwitchingSession = false }

        clearBufferedDeltas()
        pendingPermission = nil
        messages = []
        contextUsage = nil
        liveStatusText = ""

        if let prevId = activeSessionId {
            await acpClient.closeSession(sessionId: prevId)
        }

        let initRes = try await acpClient.newSession(cwd: cwd)
        applySessionInit(initRes)
    }

    private func openExistingSession(sessionId: String, cwd: String) async throws {
        isSwitchingSession = true
        defer { isSwitchingSession = false }

        clearBufferedDeltas()
        pendingPermission = nil
        messages = []
        contextUsage = nil
        liveStatusText = "正在回放历史记录…"

        if let prevId = activeSessionId, prevId != sessionId {
            await acpClient.closeSession(sessionId: prevId)
        }

        activeSessionId = sessionId
        let initRes = try await acpClient.loadSession(sessionId: sessionId, cwd: cwd)
        flushBufferedDeltasNow()
        applySessionInit(initRes)

        // Finalize any replayed messages so none remain in streaming state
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
        if !initRes.availableModels.isEmpty {
            availableModels = initRes.availableModels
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
        let sidToRestore = messages.isEmpty ? nil : activeSessionId
        Task {
            await connectAndInitialize(restoreSessionId: sidToRestore)
        }
    }

    // MARK: - Prompt Execution & Cancellation

    func sendCurrentDraft() {
        let trimmed = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!trimmed.isEmpty || !attachments.isEmpty), !isStreaming else { return }
        guard connectionState == .ready else { return }

        let outgoingAttachments = attachments
        draftText = ""
        attachments = []

        sendPrompt(text: trimmed, attachments: outgoingAttachments)
    }

    func sendPrompt(text: String, attachments: [ChatAttachment] = []) {
        guard let sid = activeSessionId, !isStreaming else { return }

        wasCanceledByUser = false
        pendingPermission = nil
        activeTurnStartedAt = Date().timeIntervalSince1970

        let userMsg = ChatMessage(
            role: .user,
            text: text,
            attachments: attachments,
            timestamp: Date()
        )
        messages.append(userMsg)

        let assistantMsg = ChatMessage(
            role: .assistant,
            text: "",
            modelName: currentModelDisplayName,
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
            do {
                let result = try await self.acpClient.sendPrompt(
                    sessionId: sid,
                    text: text,
                    attachments: attachments
                )
                self.finishTurn(result: result, userPrompt: text)
            } catch is CancellationError {
                self.finalizeCanceledTurn()
            } catch {
                self.finalizeErrorTurn(error.localizedDescription)
            }
        }
    }

    func stopGeneration() {
        guard isStreaming, let sid = activeSessionId else { return }
        wasCanceledByUser = true
        pendingPermission = nil
        liveStatusText = "正在停止…"

        Task {
            await acpClient.cancelTurn(sessionId: sid)
        }

        // Guarantee responsive UI feedback even if server takes a moment to unwind
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard let self, self.isStreaming, self.wasCanceledByUser else { return }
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
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            return
        }
        let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            .appendingPathComponent("AGYSpark/PastedImages", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        let fileURL = cacheDir.appendingPathComponent("clipboard-\(Int(Date().timeIntervalSince1970)).png")
        do {
            try png.write(to: fileURL)
            addAttachments(urls: [fileURL])
        } catch {}
    }

    // MARK: - Slash Command Actions

    func triggerSlashCommandPalette() {
        guard connectionState == .ready else { return }
        if !draftText.hasPrefix("/") {
            draftText = "/"
        }
        focusSlashTrigger += 1
    }

    func cycleModel() {
        guard let opt = modelOption, !opt.options.isEmpty else { return }
        let idx = opt.options.firstIndex(where: { $0.value == opt.currentValue }) ?? -1
        let next = opt.options[(idx + 1) % opt.options.count]
        updateConfigOption(configId: opt.id, value: next.value)
        liveStatusText = "已切换模型：\(next.name)"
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

        // Deduplicate identical URLs if both NSApplicationDelegate and SwiftUI .onOpenURL fire
        let now = Date()
        if lastHandledURLString == url.absoluteString,
           now.timeIntervalSince(lastHandledURLDate) < 0.5 {
            return
        }
        lastHandledURLString = url.absoluteString
        lastHandledURLDate = now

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
        var didChangeWorkspace = false
        if let cwd = query("cwd"), !cwd.isEmpty {
            let dirURL = URL(fileURLWithPath: cwd).standardizedFileURL
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: dirURL.path, isDirectory: &isDir), isDir.boolValue {
                if dirURL != workingDirectory.standardizedFileURL {
                    didChangeWorkspace = true
                    selectWorkingDirectory(dirURL)
                }
            }
        }

        if host == "open", let sid = query("session"), !sid.isEmpty {
            if connectionState == .ready && !didChangeWorkspace {
                if let existing = sessions.first(where: { $0.sessionId == sid }) {
                    selectSession(existing)
                } else {
                    Task { try? await openExistingSession(sessionId: sid, cwd: workingDirectory.path) }
                }
            } else {
                pendingOpenSessionId = sid
            }
        } else if host == "new" {
            if connectionState == .ready && !didChangeWorkspace {
                startNewConversation()
            }
        } else if host == "config" {
            applyIncomingConfigParams(model: query("model"), effort: query("effort"), mode: query("mode"))
        } else if host == "ask", let prompt = query("text"), !prompt.isEmpty {
            applyIncomingConfigParams(model: query("model"), effort: query("effort"), mode: query("mode"))
            let sendFlag = query("send")?.lowercased()
            let shouldSend = (sendFlag == "1" || sendFlag == "true" || sendFlag == "yes")
            if connectionState == .ready && !didChangeWorkspace {
                draftText = prompt
                if shouldSend && !isStreaming {
                    sendCurrentDraft()
                }
            } else {
                pendingAutoAskPrompt = prompt
                pendingAutoAskShouldSend = shouldSend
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
        guard let agyPath = agyBinaryPath else { return }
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
            if isStreaming {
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
            liveStatusText = "深度思考中…"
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
            liveStatusText = "正在生成回复…"

            let snippet = messages[idx].text
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !snippet.isEmpty {
                let tail = snippet.count > 72 ? "…" + String(snippet.suffix(70)) : snippet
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

        // Auto-aggregate changed files when a mutating tool executes
        let latestTool = messages[targetIndex].toolCalls.first(where: { $0.id == item.id }) ?? item
        if latestTool.isMutatingFile && !latestTool.filePaths.isEmpty {
            for path in latestTool.filePaths {
                if let fileIdx = messages[targetIndex].changedFiles.firstIndex(where: { $0.path == path }) {
                    if latestTool.status == .completed {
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
        guard notchSyncEnabled, let sid = activeSessionId else { return }
        let changedFiles = currentTurnChangedFilesDTO()
        let payload = NotchIslandBridge.SyncPayload(
            sessionId: sid,
            workspace: currentWorkspaceDisplayName,
            cwd: workingDirectory.path,
            model: currentModelValue,
            thoughtLevel: thoughtLevelOption?.currentValue ?? "",
            executionMode: modeOption?.currentValue ?? "",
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
}
