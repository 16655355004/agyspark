import Foundation

enum ACPClientError: LocalizedError, Sendable {
    case notRunning
    case binaryNotFound
    case launchFailed(String)
    case rpcError(code: Int, message: String)
    case invalidResponse(String)
    case timeout(String)
    case processTerminated(Int32, String)

    var errorDescription: String? {
        switch self {
        case .notRunning:
            return "AGYSpark 引擎尚未启动"
        case .binaryNotFound:
            return "未检测到官方 agy CLI（预期路径 ~/.local/bin/agy）"
        case .launchFailed(let msg):
            return "无法启动 AGYSpark 引擎：\(msg)"
        case .rpcError(let code, let message):
            return "AGYSpark 引擎错误 (\(code))：\(message)"
        case .invalidResponse(let msg):
            return "AGYSpark 引擎返回格式异常：\(msg)"
        case .timeout(let method):
            return "等待 \(method) 响应超时"
        case .processTerminated(let status, let err):
            let clean = err.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty {
                return "AGYSpark 引擎已退出 (\(status))：\(String(clean.prefix(240)))"
            }
            return "AGYSpark 引擎异常退出（退出码 \(status)）"
        }
    }
}

/// Strictly compliant Agent Client Protocol (ACP) stdio client for official `agy acp`.
/// All subprocess I/O, NDJSON framing, and JSON-RPC decoding happen off the main thread.
actor ACPClient {
    typealias EventHandler = @Sendable (ACPStreamEvent) -> Void

    private var process: Process?
    private var stdinHandle: FileHandle?
    private var stdoutPipe: Pipe?
    private var stderrPipe: Pipe?

    private var nextRequestID: Int = 1
    private var pendingRequests: [Int: CheckedContinuation<JSONValue, Error>] = [:]
    private var replaySessionIDs: Set<String> = []
    private var isStopping = false
    private(set) var isSandboxEnabled = true
    private(set) var initializeInfo: ACPInitializeInfo?

    private var eventHandler: EventHandler?
    private let stderrBuffer = LockedStderrBuffer()

    func setEventHandler(_ handler: @escaping EventHandler) {
        self.eventHandler = handler
    }

    var isRunning: Bool {
        process?.isRunning ?? false
    }

    // MARK: - Lifecycle

    func start(agyPath: String, sandbox: Bool, initTimeoutSeconds: TimeInterval = 15) async throws -> ACPInitializeInfo {
        await stop()

        isStopping = false
        isSandboxEnabled = sandbox
        stderrBuffer.clear()

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: agyPath)
        var args = ["acp"]
        if sandbox {
            args.append("--sandbox")
        }
        proc.arguments = args
        proc.environment = ProcessSupervisor.cleanAgyEnvironment()

        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        let lineBuffer = LockedNDJSONBuffer()
        let errAccumulator = stderrBuffer

        outPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            let lines = lineBuffer.append(chunk)
            guard !lines.isEmpty else { return }
            Task { [weak self] in
                await self?.processIncomingLines(lines)
            }
        }

        errPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            errAccumulator.append(chunk)
        }

        proc.terminationHandler = { [weak self] finished in
            outPipe.fileHandleForReading.readabilityHandler = nil
            errPipe.fileHandleForReading.readabilityHandler = nil
            ProcessSupervisor.shared.unregister(pid: finished.processIdentifier)
            let trailing = lineBuffer.flushRemainder()
            let errText = errAccumulator.tailString()
            let exitStatus = finished.terminationStatus
            Task { [weak self] in
                guard let self else { return }
                if !trailing.isEmpty {
                    await self.processIncomingLines(trailing)
                }
                await self.handleTermination(status: exitStatus, stderrTail: errText)
            }
        }

        do {
            try proc.run()
        } catch {
            outPipe.fileHandleForReading.readabilityHandler = nil
            errPipe.fileHandleForReading.readabilityHandler = nil
            throw ACPClientError.launchFailed(error.localizedDescription)
        }

        ProcessSupervisor.shared.register(proc)
        self.process = proc
        self.stdinHandle = inPipe.fileHandleForWriting
        self.stdoutPipe = outPipe
        self.stderrPipe = errPipe

        let initParams: [String: Any] = [
            "protocolVersion": 1,
            "clientCapabilities": [
                "fs": [
                    "readTextFile": false,
                    "writeTextFile": false
                ],
                "terminal": false
            ],
            "clientInfo": [
                "name": "AGYSpark",
                "version": "0.2.0"
            ]
        ]

        let result = try await sendRequest(method: "initialize", params: initParams, timeoutSeconds: initTimeoutSeconds)
        let caps = result["agentCapabilities"]
        let promptCaps = caps?["promptCapabilities"]
        let sessionCaps = caps?["sessionCapabilities"] ?? caps?["session_capabilities"]
        let agentInfo = result["agentInfo"]

        let info = ACPInitializeInfo(
            serverName: agentInfo?["name"]?.stringValue ?? "Antigravity ACP Server",
            serverVersion: agentInfo?["version"]?.stringValue ?? "",
            supportsImages: promptCaps?["image"]?.boolValue ?? true,
            supportsEmbeddedContext: promptCaps?["embeddedContext"]?.boolValue ?? true,
            supportsLoadSession: caps?["loadSession"]?.boolValue ?? true,
            supportsListSessions: sessionCaps?["list"] != nil
        )
        self.initializeInfo = info
        return info
    }

    func stop() async {
        isStopping = true

        let pending = pendingRequests
        pendingRequests.removeAll()
        for (_, cont) in pending {
            cont.resume(throwing: CancellationError())
        }
        replaySessionIDs.removeAll()

        stdoutPipe?.fileHandleForReading.readabilityHandler = nil
        stderrPipe?.fileHandleForReading.readabilityHandler = nil
        try? stdinHandle?.close()
        stdinHandle = nil

        if let proc = process {
            process = nil
            await Task.detached(priority: .utility) {
                ProcessSupervisor.shared.terminate(proc, graceSeconds: 0.8)
            }.value
        }

        stdoutPipe = nil
        stderrPipe = nil
        initializeInfo = nil
    }

    // MARK: - ACP RPC Methods

    func listSessions() async throws -> [ACPSessionSummary] {
        let result = try await sendRequest(method: "session/list", params: [:], timeoutSeconds: 12)
        guard let arr = result["sessions"]?.arrayValue else {
            return []
        }
        let isoWithFrac = ISO8601DateFormatter()
        isoWithFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoBasic = ISO8601DateFormatter()
        isoBasic.formatOptions = [.withInternetDateTime]

        var items: [ACPSessionSummary] = []
        items.reserveCapacity(arr.count)
        for entry in arr {
            guard let sid = entry["sessionId"]?.stringValue, !sid.isEmpty else { continue }
            let cwd = entry["cwd"]?.stringValue ?? NSHomeDirectory()
            let title = entry["title"]?.stringValue ?? ""
            let updatedStr = entry["updatedAt"]?.stringValue ?? ""
            let date = isoWithFrac.date(from: updatedStr) ?? isoBasic.date(from: updatedStr) ?? Date.distantPast
            items.append(ACPSessionSummary(sessionId: sid, cwd: cwd, title: title, updatedAt: date))
        }
        return items.sorted { $0.updatedAt > $1.updatedAt }
    }

    func newSession(cwd: String) async throws -> ACPSessionInitResult {
        let params: [String: Any] = [
            "cwd": cwd,
            "mcpServers": []
        ]
        let result = try await sendRequest(method: "session/new", params: params, timeoutSeconds: 18)
        return try Self.parseSessionInitResult(result, fallbackSessionId: nil)
    }

    func loadSession(sessionId: String, cwd: String) async throws -> ACPSessionInitResult {
        replaySessionIDs.insert(sessionId)
        defer { replaySessionIDs.remove(sessionId) }

        let params: [String: Any] = [
            "sessionId": sessionId,
            "cwd": cwd,
            "mcpServers": []
        ]
        let result = try await sendRequest(method: "session/load", params: params, timeoutSeconds: 20)
        return try Self.parseSessionInitResult(result, fallbackSessionId: sessionId)
    }

    func closeSession(sessionId: String) async {
        _ = try? await sendRequest(
            method: "session/close",
            params: ["sessionId": sessionId],
            timeoutSeconds: 4
        )
    }

    func setConfigOption(sessionId: String, configId: String, value: String) async throws -> [ACPConfigOption] {
        let params: [String: Any] = [
            "sessionId": sessionId,
            "configId": configId,
            "value": value
        ]
        let result = try await sendRequest(method: "session/set_config_option", params: params, timeoutSeconds: 12)
        return Self.parseConfigOptions(result["configOptions"])
    }

    func sendPrompt(sessionId: String, text: String, attachments: [ChatAttachment]) async throws -> ACPPromptResult {
        var blocks: [[String: Any]] = []

        var nonImagePaths: [String] = []
        for att in attachments {
            if att.isImage && att.fileSize <= 10 * 1024 * 1024,
               let data = try? Data(contentsOf: att.url) {
                blocks.append([
                    "type": "image",
                    "mimeType": att.mimeType,
                    "data": data.base64EncodedString()
                ])
            } else {
                nonImagePaths.append(att.url.path)
            }
        }

        var finalText = text
        if !nonImagePaths.isEmpty {
            let listText = nonImagePaths.map { "- \($0)" }.joined(separator: "\n")
            if finalText.isEmpty {
                finalText = "请查看以下文件：\n\(listText)"
            } else {
                finalText += "\n\n[附带文件路径]\n\(listText)"
            }
        }

        if !finalText.isEmpty {
            blocks.insert([
                "type": "text",
                "text": finalText
            ], at: 0)
        }

        let params: [String: Any] = [
            "sessionId": sessionId,
            "prompt": blocks
        ]

        // Long-running agentic turns can take several minutes; cancel via session/cancel
        let result = try await sendRequest(method: "session/prompt", params: params, timeoutSeconds: nil)
        let stopReason = result["stopReason"]?.stringValue ?? "end_turn"
        let usage = Self.parseTurnUsage(result["usage"])
        return ACPPromptResult(stopReason: stopReason, usage: usage)
    }

    func cancelTurn(sessionId: String) {
        sendJSONObject([
            "jsonrpc": "2.0",
            "method": "session/cancel",
            "params": ["sessionId": sessionId]
        ])
    }

    func respondPermission(requestID: Int, optionId: String) {
        sendJSONObject([
            "jsonrpc": "2.0",
            "id": requestID,
            "result": [
                "outcome": [
                    "outcome": "selected",
                    "optionId": optionId
                ]
            ]
        ])
    }

    func cancelPermission(requestID: Int) {
        sendJSONObject([
            "jsonrpc": "2.0",
            "id": requestID,
            "result": [
                "outcome": [
                    "outcome": "cancelled"
                ]
            ]
        ])
    }

    // MARK: - JSON-RPC Transport

    private func sendRequest(method: String, params: [String: Any], timeoutSeconds: TimeInterval?) async throws -> JSONValue {
        guard isRunning, stdinHandle != nil else {
            throw ACPClientError.notRunning
        }

        let reqID = nextRequestID
        nextRequestID += 1

        let payload: [String: Any] = [
            "jsonrpc": "2.0",
            "id": reqID,
            "method": method,
            "params": params
        ]

        return try await withCheckedThrowingContinuation { continuation in
            pendingRequests[reqID] = continuation
            sendJSONObject(payload)

            if let timeoutSeconds {
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(timeoutSeconds))
                    await self?.failRequestIfPending(reqID, error: ACPClientError.timeout(method))
                }
            }
        }
    }

    private func failRequestIfPending(_ reqID: Int, error: Error) {
        if let cont = pendingRequests.removeValue(forKey: reqID) {
            cont.resume(throwing: error)
        }
    }

    private func sendJSONObject(_ obj: [String: Any]) {
        guard let handle = stdinHandle else { return }
        guard var data = try? JSONSerialization.data(withJSONObject: obj, options: []) else { return }
        data.append(0x0A)
        do {
            try handle.write(contentsOf: data)
        } catch {
            // Process pipe closed; termination handler will surface errors cleanly
        }
    }

    // MARK: - Incoming Frame Processing

    private func processIncomingLines(_ lines: [String]) {
        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("{"),
                  let data = trimmed.data(using: .utf8),
                  let rawObj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }

            let msg = JSONValue(any: rawObj)
            let method = msg["method"]?.stringValue
            let reqID = msg["id"]?.intValue

            if let method, let reqID {
                // Server-to-client JSON-RPC request (e.g. session/request_permission)
                handleServerRequest(id: reqID, method: method, params: msg["params"])
            } else if let method {
                // Server notification (e.g. session/update)
                handleNotification(method: method, params: msg["params"])
            } else if let reqID {
                // Response to our request
                if let cont = pendingRequests.removeValue(forKey: reqID) {
                    if let err = msg["error"] {
                        let code = err["code"]?.intValue ?? -1
                        let message = err["message"]?.stringValue ?? "Unknown RPC error"
                        cont.resume(throwing: ACPClientError.rpcError(code: code, message: message))
                    } else if let res = msg["result"] {
                        cont.resume(returning: res)
                    } else {
                        cont.resume(returning: .object([:]))
                    }
                }
            }
        }
    }

    private func handleServerRequest(id: Int, method: String, params: JSONValue?) {
        if method == "session/request_permission" {
            let sessionId = params?["sessionId"]?.stringValue ?? ""
            let toolCall = params?["toolCall"]
            let toolName = toolCall?["name"]?.stringValue ?? ""
            let toolTitle = toolCall?["title"]?.stringValue ?? (toolName.isEmpty ? "工具执行请求" : toolName)
            let summary = Self.extractToolDetail(name: toolName, toolCall: toolCall)
            let rawOptions = params?["options"]?.arrayValue ?? []
            var options: [ACPPermissionOption] = rawOptions.compactMap { opt in
                guard let optId = opt["optionId"]?.stringValue else { return nil }
                return ACPPermissionOption(
                    optionId: optId,
                    name: opt["name"]?.stringValue ?? optId,
                    kind: opt["kind"]?.stringValue ?? ""
                )
            }
            if options.isEmpty {
                options = [
                    ACPPermissionOption(optionId: "allow_once", name: "Allow once", kind: "allow_once"),
                    ACPPermissionOption(optionId: "reject_once", name: "Reject", kind: "reject_once")
                ]
            }
            let req = ACPPermissionRequest(
                requestID: id,
                sessionId: sessionId,
                toolName: toolName,
                toolTitle: toolTitle,
                summary: summary.isEmpty ? toolTitle : summary,
                options: options
            )
            eventHandler?(.permissionRequested(req))
        } else {
            // Unsupported client-side method: respond cleanly with JSON-RPC Method Not Found
            sendJSONObject([
                "jsonrpc": "2.0",
                "id": id,
                "error": [
                    "code": -32601,
                    "message": "Method \(method) not implemented by client"
                ]
            ])
        }
    }

    private func handleNotification(method: String, params: JSONValue?) {
        guard method == "session/update",
              let sessionId = params?["sessionId"]?.stringValue,
              let update = params?["update"],
              let updateType = update["sessionUpdate"]?.stringValue else {
            return
        }

        let isReplay = replaySessionIDs.contains(sessionId)

        switch updateType {
        case "user_message_chunk":
            if let text = update["content"]?["text"]?.stringValue, !text.isEmpty {
                eventHandler?(.userMessageChunk(sessionId: sessionId, text: text, isReplay: isReplay))
            }

        case "agent_thought_chunk":
            if let text = update["content"]?["text"]?.stringValue, !text.isEmpty {
                eventHandler?(.agentThoughtChunk(sessionId: sessionId, text: text, isReplay: isReplay))
            }

        case "agent_message_chunk":
            if let text = update["content"]?["text"]?.stringValue, !text.isEmpty {
                eventHandler?(.agentMessageChunk(sessionId: sessionId, text: text, isReplay: isReplay))
            }

        case "tool_call":
            if let item = Self.parseToolCall(update) {
                eventHandler?(.toolCall(sessionId: sessionId, item: item, isReplay: isReplay))
            }

        case "tool_call_update":
            if let item = Self.parseToolCall(update) {
                eventHandler?(.toolCallUpdate(sessionId: sessionId, item: item, isReplay: isReplay))
            }

        case "config_option_update":
            let opts = Self.parseConfigOptions(update["configOptions"])
            if !opts.isEmpty {
                eventHandler?(.configOptionsUpdated(sessionId: sessionId, options: opts))
            }

        case "usage_update":
            let used = update["used"]?.intValue ?? 0
            let size = update["size"]?.intValue ?? 0
            if size > 0 {
                eventHandler?(.usageUpdated(sessionId: sessionId, usage: ContextUsage(used: used, size: size)))
            }

        case "available_commands_update":
            let raw = update["availableCommands"]?.arrayValue ?? []
            let cmds: [ACPAvailableCommand] = raw.compactMap { entry in
                guard let name = entry["name"]?.stringValue, !name.isEmpty else { return nil }
                return ACPAvailableCommand(name: name, description: entry["description"]?.stringValue ?? "")
            }
            eventHandler?(.availableCommandsUpdated(sessionId: sessionId, commands: cmds))

        case "session_info_update":
            if let title = update["title"]?.stringValue, !title.isEmpty {
                eventHandler?(.sessionInfoUpdated(sessionId: sessionId, title: title))
            }

        default:
            break
        }
    }

    private func handleTermination(status: Int32, stderrTail: String) {
        let wasIntentional = isStopping
        process = nil
        stdinHandle = nil
        stdoutPipe = nil
        stderrPipe = nil

        let pending = pendingRequests
        pendingRequests.removeAll()
        let err: Error = wasIntentional
            ? CancellationError()
            : ACPClientError.processTerminated(status, stderrTail)
        for (_, cont) in pending {
            cont.resume(throwing: err)
        }

        if !wasIntentional {
            eventHandler?(.processExited(status: status, stderrTail: stderrTail))
        }
    }

    // MARK: - Parsers

    private static func parseSessionInitResult(_ result: JSONValue, fallbackSessionId: String?) throws -> ACPSessionInitResult {
        let sid = result["sessionId"]?.stringValue ?? fallbackSessionId ?? ""
        guard !sid.isEmpty else {
            throw ACPClientError.invalidResponse("missing sessionId")
        }

        let configOptions = parseConfigOptions(result["configOptions"])
        let modelsObj = result["models"]
        let currentModelId = modelsObj?["currentModelId"]?.stringValue
        let availableModels: [ACPModelEntry] = (modelsObj?["availableModels"]?.arrayValue ?? []).compactMap { entry in
            guard let id = entry["modelId"]?.stringValue else { return nil }
            return ACPModelEntry(modelId: id, name: entry["name"]?.stringValue ?? id)
        }
        let tierName = result["_meta"]?["antigravity"]?["tier"]?["name"]?.stringValue

        return ACPSessionInitResult(
            sessionId: sid,
            configOptions: configOptions,
            currentModelId: currentModelId,
            availableModels: availableModels,
            tierName: tierName
        )
    }

    private static func parseConfigOptions(_ value: JSONValue?) -> [ACPConfigOption] {
        guard let arr = value?.arrayValue else { return [] }
        return arr.compactMap { entry in
            guard let id = entry["id"]?.stringValue else { return nil }
            let name = entry["name"]?.stringValue ?? id
            let category = entry["category"]?.stringValue ?? id
            let current = entry["currentValue"]?.stringValue ?? ""
            let choices: [ACPConfigChoice] = (entry["options"]?.arrayValue ?? []).compactMap { opt in
                guard let val = opt["value"]?.stringValue else { return nil }
                return ACPConfigChoice(
                    value: val,
                    name: opt["name"]?.stringValue ?? val,
                    description: opt["description"]?.stringValue ?? ""
                )
            }
            return ACPConfigOption(
                id: id,
                name: name,
                category: category,
                currentValue: current,
                options: choices
            )
        }
    }

    private static func parseTurnUsage(_ value: JSONValue?) -> TurnUsage? {
        guard let obj = value?.objectValue else { return nil }
        return TurnUsage(
            inputTokens: obj["inputTokens"]?.intValue ?? 0,
            outputTokens: obj["outputTokens"]?.intValue ?? 0,
            cachedReadTokens: obj["cachedReadTokens"]?.intValue ?? 0,
            thoughtTokens: obj["thoughtTokens"]?.intValue ?? 0,
            totalTokens: obj["totalTokens"]?.intValue ?? 0
        )
    }

    private static let mutatingToolNames: Set<String> = [
        "edit_file", "write_file", "write_to_file",
        "replace_file_content", "multi_replace_file_content",
        "sed_file", "notebook_edit"
    ]

    private static let creatingToolNames: Set<String> = [
        "write_file", "write_to_file"
    ]

    private static func parseToolCall(_ update: JSONValue) -> ACPToolCallItem? {
        guard let callID = update["toolCallId"]?.stringValue, !callID.isEmpty else { return nil }
        let name = update["name"]?.stringValue ?? ""
        let kind = update["kind"]?.stringValue ?? ""
        let title = update["title"]?.stringValue ?? ""
        let statusRaw = update["status"]?.stringValue ?? "in_progress"
        let status: ACPToolCallStatus
        switch statusRaw {
        case "completed": status = .completed
        case "failed", "error": status = .failed
        case "pending": status = .pending
        default: status = .inProgress
        }

        var paths: [String] = []
        if let locs = update["locations"]?.arrayValue {
            for loc in locs {
                if let p = loc["path"]?.stringValue, !p.isEmpty, !paths.contains(p) {
                    paths.append(p)
                }
            }
        }
        let argDict = update["args"] ?? update["rawInput"]
        for key in ["Path", "path", "TargetFile", "targetFile", "FilePath", "filePath"] {
            if let p = argDict?[key]?.stringValue, !p.isEmpty, !paths.contains(p) {
                paths.append(p)
            }
        }

        let isMutating = mutatingToolNames.contains(name) || kind == "edit" || kind == "write"
        let isCreating = creatingToolNames.contains(name) || kind == "write"
        let detail = extractToolDetail(name: name, toolCall: update)
        let rawArgsText = Self.formatJSONPreview(argDict, maxChars: 1200)
        let outputText = Self.extractToolOutputSummary(update)

        return ACPToolCallItem(
            id: callID,
            name: name,
            kind: kind,
            title: title,
            status: status,
            detail: detail,
            filePaths: paths,
            isMutatingFile: isMutating,
            isCreatingFile: isCreating,
            startedAt: Date(),
            endedAt: (status == .completed || status == .failed) ? Date() : nil,
            rawArguments: rawArgsText,
            outputSummary: outputText
        )
    }

    private static func formatJSONPreview(_ val: JSONValue?, maxChars: Int) -> String {
        guard let val else { return "" }
        func render(_ v: JSONValue, indent: Int) -> String {
            switch v {
            case .null: return "null"
            case .bool(let b): return b ? "true" : "false"
            case .int(let i): return "\(i)"
            case .double(let d): return "\(d)"
            case .string(let s): return s
            case .array(let arr):
                return arr.prefix(8).map { render($0, indent: indent + 1) }.joined(separator: ", ")
            case .object(let dict):
                return dict.sorted { $0.key < $1.key }
                    .map { k, v in "\(k): \(render(v, indent: indent + 1))" }
                    .joined(separator: "\n")
            }
        }
        let text = render(val, indent: 0).trimmingCharacters(in: .whitespacesAndNewlines)
        if text.count > maxChars {
            return String(text.prefix(maxChars)) + "…"
        }
        return text
    }

    private static func extractToolOutputSummary(_ update: JSONValue) -> String {
        if let contentArr = update["content"]?.arrayValue {
            let texts = contentArr.compactMap { entry -> String? in
                if let t = entry["content"]?["text"]?.stringValue ?? entry["text"]?.stringValue {
                    return t
                }
                return nil
            }
            let joined = texts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                return String(joined.prefix(1500))
            }
        }
        if let rawOut = update["rawOutput"] {
            return formatJSONPreview(rawOut, maxChars: 1500)
        }
        return ""
    }

    private static func extractToolDetail(name: String, toolCall: JSONValue?) -> String {
        let args = toolCall?["args"] ?? toolCall?["rawInput"]
        if name == "run_command" {
            if let summary = args?["toolSummary"]?.stringValue, !summary.isEmpty {
                return String(summary.prefix(44))
            }
            if let cmd = args?["CommandLine"]?.stringValue ?? args?["command"]?.stringValue, !cmd.isEmpty {
                return String(cmd.replacingOccurrences(of: "\n", with: " ").prefix(48))
            }
        }
        if name == "search_web" {
            if let q = args?["query"]?.stringValue, !q.isEmpty {
                return String(q.prefix(44))
            }
        }
        if name == "grep_search" {
            if let q = args?["Query"]?.stringValue ?? args?["pattern"]?.stringValue, !q.isEmpty {
                return String(q.prefix(40))
            }
        }
        for key in ["Path", "path", "TargetFile", "DirectoryPath"] {
            if let p = args?[key]?.stringValue, !p.isEmpty {
                return URL(fileURLWithPath: p).lastPathComponent
            }
        }
        if let loc = toolCall?["locations"]?.arrayValue?.first?["path"]?.stringValue, !loc.isEmpty {
            return URL(fileURLWithPath: loc).lastPathComponent
        }
        if let title = toolCall?["title"]?.stringValue, !title.isEmpty {
            return String(title.prefix(44))
        }
        return ""
    }
}

// MARK: - Thread-Safe Streaming Buffers

private final class LockedNDJSONBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()

    func append(_ chunk: Data) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        buffer.append(chunk)

        var lines: [String] = []
        while let newline = buffer.firstRange(of: Data([0x0A])) {
            let lineData = buffer.subdata(in: buffer.startIndex..<newline.lowerBound)
            buffer.removeSubrange(buffer.startIndex..<newline.upperBound)
            if let line = String(data: lineData, encoding: .utf8), !line.isEmpty {
                lines.append(line)
            }
        }
        return lines
    }

    func flushRemainder() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        guard !buffer.isEmpty else { return [] }
        let str = String(data: buffer, encoding: .utf8) ?? ""
        buffer.removeAll()
        return str.isEmpty ? [] : [str]
    }
}

private final class LockedStderrBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private let maxBytes = 32_768

    func append(_ chunk: Data) {
        lock.lock()
        defer { lock.unlock() }
        data.append(chunk)
        if data.count > maxBytes {
            data.removeFirst(data.count - maxBytes)
        }
    }

    func clear() {
        lock.lock()
        data.removeAll()
        lock.unlock()
    }

    func tailString() -> String {
        lock.lock()
        defer { lock.unlock() }
        return String(data: data, encoding: .utf8) ?? ""
    }
}
