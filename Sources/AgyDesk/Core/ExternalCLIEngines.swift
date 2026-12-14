import Foundation

// MARK: - Unified External Agent Streaming Events & Results

enum ExternalTurnEvent: Sendable {
    case sessionEstablished(String)
    case thoughtDelta(String)
    case textDelta(String)
    case toolCall(ACPToolCallItem)
    case fileChanged(path: String, isCreated: Bool)
    case statusHint(String)
}

struct ExternalTurnResult: Sendable {
    let sessionId: String?
    let finalText: String
    let thinkingText: String
    let usage: TurnUsage?
    let wasCanceled: Bool
}

enum ExternalCLIError: LocalizedError, Sendable {
    case binaryNotFound(String)
    case launchFailed(String)
    case executionFailed(String)

    var errorDescription: String? {
        switch self {
        case .binaryNotFound(let name):
            return "未检测到官方 \(name) CLI，请确认已安装并登录"
        case .launchFailed(let msg):
            return "启动外部 CLI 失败：\(msg)"
        case .executionFailed(let msg):
            return msg
        }
    }
}

// MARK: - CLI Discovery & Environment Builder (Finder-safe NVM/Homebrew PATH)

enum ExternalCLIDiscovery {
    static func locateBinary(named name: String) -> String? {
        let fm = FileManager.default
        let home = NSHomeDirectory()

        var candidates: [String] = [
            "\(home)/.local/bin/\(name)",
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
            "\(home)/.volta/bin/\(name)",
            "\(home)/.bun/bin/\(name)",
            "\(home)/.npm-global/bin/\(name)",
            "\(home)/.claude/local/\(name)"
        ]

        // Scan NVM node installations (newest semantic version first)
        let nvmDir = "\(home)/.nvm/versions/node"
        if let versions = try? fm.contentsOfDirectory(atPath: nvmDir) {
            let sorted = versions.sorted { lhs, rhs in
                lhs.compare(rhs, options: .numeric) == .orderedDescending
            }
            for ver in sorted {
                candidates.append("\(nvmDir)/\(ver)/bin/\(name)")
            }
        }

        // Scan fnm / asdf / mise shims
        candidates.append("\(home)/.local/share/mise/shims/\(name)")
        candidates.append("\(home)/.asdf/shims/\(name)")

        if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
            for dir in pathEnv.split(separator: ":") {
                candidates.append("\(dir)/\(name)")
            }
        }

        for path in candidates {
            if fm.isExecutableFile(atPath: path) {
                return path
            }
        }
        return nil
    }

    static func environmentForBinary(at binaryPath: String) -> [String: String] {
        var env = ProcessSupervisor.cleanAgyEnvironment()
        let binDir = URL(fileURLWithPath: binaryPath).deletingLastPathComponent().path
        var extraDirs: [String] = [binDir]

        // Ensure Node runtime is discoverable for npm-installed CLIs when launched from Finder
        let home = NSHomeDirectory()
        let nvmDir = "\(home)/.nvm/versions/node"
        if let versions = try? FileManager.default.contentsOfDirectory(atPath: nvmDir) {
            if let newest = versions.sorted(by: { $0.compare($1, options: .numeric) == .orderedDescending }).first {
                let nodeBin = "\(nvmDir)/\(newest)/bin"
                if !extraDirs.contains(nodeBin) {
                    extraDirs.append(nodeBin)
                }
            }
        }

        let prefix = extraDirs.joined(separator: ":")
        if let existing = env["PATH"], !existing.isEmpty {
            env["PATH"] = "\(prefix):\(existing)"
        } else {
            env["PATH"] = prefix
        }
        return env
    }

    static func checkVersion(binaryPath: String) async -> String {
        await Task.detached(priority: .utility) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: binaryPath)
            proc.arguments = ["--version"]
            proc.standardInput = FileHandle.nullDevice
            proc.environment = environmentForBinary(at: binaryPath)

            let outPipe = Pipe()
            let errPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = errPipe

            let collector = LineAccumulator()
            outPipe.fileHandleForReading.readabilityHandler = { h in
                let d = h.availableData
                if d.isEmpty { h.readabilityHandler = nil; return }
                collector.append(d)
            }
            errPipe.fileHandleForReading.readabilityHandler = { h in
                let d = h.availableData
                if d.isEmpty { h.readabilityHandler = nil; return }
            }

            do {
                try proc.run()
            } catch {
                outPipe.fileHandleForReading.readabilityHandler = nil
                errPipe.fileHandleForReading.readabilityHandler = nil
                return ""
            }

            ProcessSupervisor.shared.register(proc)
            let timeoutItem = DispatchWorkItem {
                if proc.isRunning {
                    ProcessSupervisor.shared.terminate(proc, graceSeconds: 0.3)
                }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5, execute: timeoutItem)
            proc.waitUntilExit()
            timeoutItem.cancel()
            outPipe.fileHandleForReading.readabilityHandler = nil
            errPipe.fileHandleForReading.readabilityHandler = nil
            ProcessSupervisor.shared.unregister(pid: proc.processIdentifier)

            let firstLine = collector.fullString()
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first(where: { !$0.isEmpty }) ?? ""
            return firstLine
        }.value
    }
}

// MARK: - OpenAI Codex CLI Engine (`codex exec --json`)

actor CodexCLIClient {
    private var activeProcess: Process?
    private var isCanceling = false

    func cancelCurrentRun() {
        isCanceling = true
        if let proc = activeProcess, proc.isRunning {
            Task.detached(priority: .userInitiated) {
                ProcessSupervisor.shared.terminate(proc, graceSeconds: 0.6)
            }
        }
    }

    func runTurn(
        binaryPath: String,
        cwd: String,
        prompt: String,
        resumeThreadId: String?,
        model: String?,
        reasoningEffort: String? = nil,
        sandboxMode: String,
        attachments: [ChatAttachment],
        onEvent: @escaping @Sendable (ExternalTurnEvent) -> Void
    ) async throws -> ExternalTurnResult {
        isCanceling = false

        var args: [String] = ["exec"]
        if let tid = resumeThreadId, !tid.isEmpty {
            args.append("resume")
            args.append("--json")
            args.append("--skip-git-repo-check")
            args.append("-c")
            args.append("sandbox_mode=\"\(sandboxMode)\"")
            if let effort = reasoningEffort, !effort.isEmpty, effort != "default" {
                args.append("-c")
                args.append("model_reasoning_effort=\"\(effort)\"")
            }
            if let model, !model.isEmpty, model != "default" {
                args.append("-m")
                args.append(model)
            }
            for att in attachments where att.isImage {
                args.append("-i")
                args.append(att.url.path)
            }
            args.append(tid)
            args.append("-")
        } else {
            args.append("--json")
            args.append("--skip-git-repo-check")
            args.append("-C")
            args.append(cwd)
            args.append("-s")
            args.append(sandboxMode)
            if let effort = reasoningEffort, !effort.isEmpty, effort != "default" {
                args.append("-c")
                args.append("model_reasoning_effort=\"\(effort)\"")
            }
            if let model, !model.isEmpty, model != "default" {
                args.append("-m")
                args.append(model)
            }
            for att in attachments where att.isImage {
                args.append("-i")
                args.append(att.url.path)
            }
            args.append("-")
        }

        // Compose prompt with any non-image file paths appended cleanly
        var finalPrompt = prompt
        let nonImagePaths = attachments.filter { !$0.isImage }.map(\.url.path)
        if !nonImagePaths.isEmpty {
            let listText = nonImagePaths.map { "- \($0)" }.joined(separator: "\n")
            finalPrompt += "\n\n[附带文件路径]\n\(listText)"
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: binaryPath)
        proc.arguments = args
        proc.currentDirectoryURL = URL(fileURLWithPath: cwd)
        proc.environment = ExternalCLIDiscovery.environmentForBinary(at: binaryPath)

        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        let parser = CodexStreamParser(cwd: cwd, onEvent: onEvent)
        let lineSplitter = NDJSONLineSplitter()
        let stderrAccumulator = LineAccumulator()

        outPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            let lines = lineSplitter.append(chunk)
            for line in lines {
                parser.process(line: line)
            }
        }

        errPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            stderrAccumulator.append(chunk)
        }

        do {
            try proc.run()
        } catch {
            outPipe.fileHandleForReading.readabilityHandler = nil
            errPipe.fileHandleForReading.readabilityHandler = nil
            throw ExternalCLIError.launchFailed(error.localizedDescription)
        }

        activeProcess = proc
        ProcessSupervisor.shared.register(proc)

        // Write full prompt to stdin and close EOF
        if let promptData = finalPrompt.data(using: .utf8) {
            try? inPipe.fileHandleForWriting.write(contentsOf: promptData)
        }
        try? inPipe.fileHandleForWriting.close()

        let exitStatus: Int32 = await withCheckedContinuation { continuation in
            proc.terminationHandler = { finished in
                continuation.resume(returning: finished.terminationStatus)
            }
        }

        outPipe.fileHandleForReading.readabilityHandler = nil
        errPipe.fileHandleForReading.readabilityHandler = nil
        ProcessSupervisor.shared.unregister(pid: proc.processIdentifier)
        activeProcess = nil

        for remainder in lineSplitter.flush() {
            parser.process(line: remainder)
        }

        let canceled = isCanceling
        isCanceling = false

        let snapshot = parser.snapshot()
        if !canceled {
            if let fatalErr = snapshot.fatalError, !fatalErr.isEmpty {
                throw ExternalCLIError.executionFailed("Codex 执行失败：\(fatalErr)")
            }
            if exitStatus != 0 && snapshot.finalText.isEmpty {
                let errTail = stderrAccumulator.tail(maxChars: 360)
                let msg = errTail.isEmpty ? "Codex 进程异常退出（退出码 \(exitStatus)）" : "Codex 错误 (\(exitStatus))：\(errTail)"
                throw ExternalCLIError.executionFailed(msg)
            }
        }

        return ExternalTurnResult(
            sessionId: snapshot.threadId ?? resumeThreadId,
            finalText: snapshot.finalText,
            thinkingText: snapshot.thinkingText,
            usage: snapshot.usage,
            wasCanceled: canceled
        )
    }
}

private final class CodexStreamParser: @unchecked Sendable {
    private let lock = NSLock()
    private let cwd: String
    private let onEvent: @Sendable (ExternalTurnEvent) -> Void

    private var threadId: String?
    private var accumulatedText = ""
    private var accumulatedThinking = ""
    private var emittedItemTextLengths: [String: Int] = [:]
    private var emittedReasoningLengths: [String: Int] = [:]
    private var usage: TurnUsage?
    private var fatalError: String?

    init(cwd: String, onEvent: @escaping @Sendable (ExternalTurnEvent) -> Void) {
        self.cwd = cwd
        self.onEvent = onEvent
    }

    struct Snapshot {
        let threadId: String?
        let finalText: String
        let thinkingText: String
        let usage: TurnUsage?
        let fatalError: String?
    }

    func snapshot() -> Snapshot {
        lock.lock()
        defer { lock.unlock() }
        return Snapshot(
            threadId: threadId,
            finalText: accumulatedText,
            thinkingText: accumulatedThinking,
            usage: usage,
            fatalError: fatalError
        )
    }

    func process(line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{"),
              let data = trimmed.data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }
        let msg = JSONValue(any: raw)
        let eventType = msg["type"]?.stringValue ?? ""

        switch eventType {
        case "thread.started":
            if let tid = msg["thread_id"]?.stringValue, !tid.isEmpty {
                lock.lock()
                threadId = tid
                lock.unlock()
                onEvent(.sessionEstablished(tid))
            }

        case "turn.started":
            onEvent(.statusHint("Codex 正在分析与执行…"))

        case "item.started", "item.updated", "item.completed":
            guard let item = msg["item"] else { return }
            handleItem(item, isCompleted: eventType == "item.completed")

        case "turn.completed":
            if let u = msg["usage"] {
                let input = u["input_tokens"]?.intValue ?? 0
                let cached = u["cached_input_tokens"]?.intValue ?? 0
                let output = u["output_tokens"]?.intValue ?? 0
                let thought = u["reasoning_output_tokens"]?.intValue ?? 0
                let parsed = TurnUsage(
                    inputTokens: input,
                    outputTokens: output,
                    cachedReadTokens: cached,
                    thoughtTokens: thought,
                    totalTokens: input + output
                )
                lock.lock()
                usage = parsed
                lock.unlock()
            }

        case "turn.failed", "error":
            let errMsg = msg["error"]?["message"]?.stringValue
                ?? msg["message"]?.stringValue
                ?? "Codex turn failed"
            lock.lock()
            fatalError = errMsg
            lock.unlock()

        default:
            break
        }
    }

    private func handleItem(_ item: JSONValue, isCompleted: Bool) {
        let itemId = item["id"]?.stringValue ?? UUID().uuidString
        let itemType = item["type"]?.stringValue ?? ""

        switch itemType {
        case "agent_message":
            guard let fullText = item["text"]?.stringValue, !fullText.isEmpty else { return }
            let delta = computeDelta(itemId: itemId, fullText: fullText, isReasoning: false)
            if !delta.isEmpty {
                onEvent(.textDelta(delta))
            }

        case "reasoning":
            guard let fullText = item["text"]?.stringValue, !fullText.isEmpty else { return }
            let delta = computeDelta(itemId: itemId, fullText: fullText, isReasoning: true)
            if !delta.isEmpty {
                onEvent(.thoughtDelta(delta))
            }

        case "command_execution":
            let cmd = item["command"]?.stringValue ?? ""
            let output = item["aggregated_output"]?.stringValue ?? ""
            let exitCode = item["exit_code"]?.intValue
            let statusRaw = item["status"]?.stringValue ?? (isCompleted ? "completed" : "in_progress")
            let status: ACPToolCallStatus
            if statusRaw == "failed" || (exitCode != nil && exitCode != 0) {
                status = .failed
            } else if statusRaw == "completed" || isCompleted {
                status = .completed
            } else {
                status = .inProgress
            }
            let tool = ACPToolCallItem(
                id: "codex-\(itemId)",
                name: "run_command",
                kind: "execute",
                title: cmd.isEmpty ? "Shell 命令" : cmd,
                status: status,
                detail: String(cmd.replacingOccurrences(of: "\n", with: " ").prefix(48)),
                filePaths: [],
                isMutatingFile: false,
                isCreatingFile: false,
                startedAt: Date(),
                endedAt: (status == .completed || status == .failed) ? Date() : nil,
                rawArguments: cmd,
                outputSummary: String(output.prefix(1500))
            )
            onEvent(.toolCall(tool))

        case "file_change":
            let changes = item["changes"]?.arrayValue ?? []
            var paths: [String] = []
            var anyCreate = false
            for ch in changes {
                if let p = ch["path"]?.stringValue, !p.isEmpty {
                    let resolved = resolvePath(p)
                    paths.append(resolved)
                    let kind = ch["kind"]?.stringValue ?? "update"
                    let isCreate = (kind == "add" || kind == "create")
                    if isCreate { anyCreate = true }
                    if isCompleted {
                        onEvent(.fileChanged(path: resolved, isCreated: isCreate))
                    }
                }
            }
            let status: ACPToolCallStatus = isCompleted ? .completed : .inProgress
            let summary = paths.map { URL(fileURLWithPath: $0).lastPathComponent }.joined(separator: ", ")
            let tool = ACPToolCallItem(
                id: "codex-\(itemId)",
                name: anyCreate ? "write_file" : "edit_file",
                kind: anyCreate ? "write" : "edit",
                title: summary.isEmpty ? "修改文件" : summary,
                status: status,
                detail: String(summary.prefix(48)),
                filePaths: paths,
                isMutatingFile: true,
                isCreatingFile: anyCreate,
                startedAt: Date(),
                endedAt: isCompleted ? Date() : nil,
                rawArguments: paths.joined(separator: "\n"),
                outputSummary: ""
            )
            onEvent(.toolCall(tool))

        case "web_search":
            let query = item["query"]?.stringValue ?? ""
            let tool = ACPToolCallItem(
                id: "codex-\(itemId)",
                name: "search_web",
                kind: "fetch",
                title: query,
                status: isCompleted ? .completed : .inProgress,
                detail: String(query.prefix(44)),
                filePaths: [],
                isMutatingFile: false,
                isCreatingFile: false,
                startedAt: Date(),
                endedAt: isCompleted ? Date() : nil,
                rawArguments: query,
                outputSummary: ""
            )
            onEvent(.toolCall(tool))

        case "mcp_tool_call":
            let server = item["server"]?.stringValue ?? "mcp"
            let toolName = item["tool"]?.stringValue ?? "tool"
            let statusRaw = item["status"]?.stringValue ?? (isCompleted ? "completed" : "in_progress")
            let status: ACPToolCallStatus = statusRaw == "failed" ? .failed : (isCompleted || statusRaw == "completed" ? .completed : .inProgress)
            let tool = ACPToolCallItem(
                id: "codex-\(itemId)",
                name: toolName,
                kind: "execute",
                title: "\(server)::\(toolName)",
                status: status,
                detail: "\(server)/\(toolName)",
                filePaths: [],
                isMutatingFile: false,
                isCreatingFile: false,
                startedAt: Date(),
                endedAt: isCompleted ? Date() : nil,
                rawArguments: "\(server)::\(toolName)",
                outputSummary: ""
            )
            onEvent(.toolCall(tool))

        default:
            break
        }
    }

    private func computeDelta(itemId: String, fullText: String, isReasoning: Bool) -> String {
        lock.lock()
        defer { lock.unlock() }

        if isReasoning {
            let prevLen = emittedReasoningLengths[itemId] ?? 0
            if fullText.count <= prevLen { return "" }
            let startIdx = fullText.index(fullText.startIndex, offsetBy: prevLen)
            let delta = String(fullText[startIdx...])
            emittedReasoningLengths[itemId] = fullText.count
            if prevLen == 0 && !accumulatedThinking.isEmpty {
                accumulatedThinking += "\n"
                return "\n" + delta
            }
            accumulatedThinking += delta
            return delta
        } else {
            let prevLen = emittedItemTextLengths[itemId] ?? 0
            if fullText.count <= prevLen { return "" }
            let startIdx = fullText.index(fullText.startIndex, offsetBy: prevLen)
            let delta = String(fullText[startIdx...])
            emittedItemTextLengths[itemId] = fullText.count
            if prevLen == 0 && !accumulatedText.isEmpty {
                accumulatedText += "\n\n"
                return "\n\n" + delta
            }
            accumulatedText += delta
            return delta
        }
    }

    private func resolvePath(_ raw: String) -> String {
        if raw.hasPrefix("/") { return raw }
        return URL(fileURLWithPath: cwd).appendingPathComponent(raw).standardizedFileURL.path
    }
}

// MARK: - Anthropic Claude Code CLI Engine (`claude -p --output-format stream-json`)

actor ClaudeCodeCLIClient {
    private var activeProcess: Process?
    private var isCanceling = false

    func cancelCurrentRun() {
        isCanceling = true
        if let proc = activeProcess, proc.isRunning {
            Task.detached(priority: .userInitiated) {
                ProcessSupervisor.shared.terminate(proc, graceSeconds: 0.6)
            }
        }
    }

    func runTurn(
        binaryPath: String,
        cwd: String,
        prompt: String,
        resumeSessionId: String?,
        model: String?,
        permissionMode: String?,
        attachments: [ChatAttachment],
        onEvent: @escaping @Sendable (ExternalTurnEvent) -> Void
    ) async throws -> ExternalTurnResult {
        isCanceling = false

        var args: [String] = [
            "-p",
            "--output-format", "stream-json",
            "--verbose",
            "--include-partial-messages"
        ]
        if let sid = resumeSessionId, !sid.isEmpty {
            args.append("--resume")
            args.append(sid)
        }
        if let model, !model.isEmpty, model != "default" {
            args.append("--model")
            args.append(model)
        }
        if let permissionMode, !permissionMode.isEmpty {
            args.append("--permission-mode")
            args.append(permissionMode)
        }

        var finalPrompt = prompt
        if !attachments.isEmpty {
            let listText = attachments.map { "- \($0.url.path)" }.joined(separator: "\n")
            finalPrompt += "\n\n[附带文件]\n\(listText)"
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: binaryPath)
        proc.arguments = args
        proc.currentDirectoryURL = URL(fileURLWithPath: cwd)
        proc.environment = ExternalCLIDiscovery.environmentForBinary(at: binaryPath)

        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        let parser = ClaudeCodeStreamParser(cwd: cwd, onEvent: onEvent)
        let lineSplitter = NDJSONLineSplitter()
        let stderrAccumulator = LineAccumulator()

        outPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            for line in lineSplitter.append(chunk) {
                parser.process(line: line)
            }
        }

        errPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            stderrAccumulator.append(chunk)
        }

        do {
            try proc.run()
        } catch {
            outPipe.fileHandleForReading.readabilityHandler = nil
            errPipe.fileHandleForReading.readabilityHandler = nil
            throw ExternalCLIError.launchFailed(error.localizedDescription)
        }

        activeProcess = proc
        ProcessSupervisor.shared.register(proc)

        if let promptData = finalPrompt.data(using: .utf8) {
            try? inPipe.fileHandleForWriting.write(contentsOf: promptData)
        }
        try? inPipe.fileHandleForWriting.close()

        let exitStatus: Int32 = await withCheckedContinuation { continuation in
            proc.terminationHandler = { finished in
                continuation.resume(returning: finished.terminationStatus)
            }
        }

        outPipe.fileHandleForReading.readabilityHandler = nil
        errPipe.fileHandleForReading.readabilityHandler = nil
        ProcessSupervisor.shared.unregister(pid: proc.processIdentifier)
        activeProcess = nil

        for remainder in lineSplitter.flush() {
            parser.process(line: remainder)
        }

        let canceled = isCanceling
        isCanceling = false

        let snapshot = parser.snapshot()
        if !canceled {
            if let fatalErr = snapshot.fatalError, !fatalErr.isEmpty {
                throw ExternalCLIError.executionFailed("Claude Code 执行失败：\(fatalErr)")
            }
            if exitStatus != 0 && snapshot.finalText.isEmpty {
                let errTail = stderrAccumulator.tail(maxChars: 360)
                let msg = errTail.isEmpty ? "Claude Code 异常退出（退出码 \(exitStatus)）" : "Claude Code 错误 (\(exitStatus))：\(errTail)"
                throw ExternalCLIError.executionFailed(msg)
            }
        }

        return ExternalTurnResult(
            sessionId: snapshot.sessionId ?? resumeSessionId,
            finalText: snapshot.finalText,
            thinkingText: snapshot.thinkingText,
            usage: snapshot.usage,
            wasCanceled: canceled
        )
    }
}

private final class ClaudeCodeStreamParser: @unchecked Sendable {
    private let lock = NSLock()
    private let cwd: String
    private let onEvent: @Sendable (ExternalTurnEvent) -> Void

    private var sessionId: String?
    private var accumulatedText = ""
    private var accumulatedThinking = ""
    private var receivedPartialDeltas = false
    private var usage: TurnUsage?
    private var fatalError: String?

    init(cwd: String, onEvent: @escaping @Sendable (ExternalTurnEvent) -> Void) {
        self.cwd = cwd
        self.onEvent = onEvent
    }

    struct Snapshot {
        let sessionId: String?
        let finalText: String
        let thinkingText: String
        let usage: TurnUsage?
        let fatalError: String?
    }

    func snapshot() -> Snapshot {
        lock.lock()
        defer { lock.unlock() }
        return Snapshot(
            sessionId: sessionId,
            finalText: accumulatedText,
            thinkingText: accumulatedThinking,
            usage: usage,
            fatalError: fatalError
        )
    }

    func process(line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{"),
              let data = trimmed.data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }
        let msg = JSONValue(any: raw)
        let eventType = msg["type"]?.stringValue ?? ""

        if let sid = msg["session_id"]?.stringValue, !sid.isEmpty {
            lock.lock()
            let changed = (sessionId == nil)
            sessionId = sid
            lock.unlock()
            if changed {
                onEvent(.sessionEstablished(sid))
            }
        }

        switch eventType {
        case "stream_event":
            guard let inner = msg["event"],
                  inner["type"]?.stringValue == "content_block_delta",
                  let delta = inner["delta"] else { return }
            let deltaType = delta["type"]?.stringValue ?? ""
            if deltaType == "text_delta", let text = delta["text"]?.stringValue, !text.isEmpty {
                lock.lock()
                receivedPartialDeltas = true
                accumulatedText += text
                lock.unlock()
                onEvent(.textDelta(text))
            } else if deltaType == "thinking_delta", let thought = delta["thinking"]?.stringValue, !thought.isEmpty {
                lock.lock()
                accumulatedThinking += thought
                lock.unlock()
                onEvent(.thoughtDelta(thought))
            }

        case "assistant":
            guard let blocks = msg["message"]?["content"]?.arrayValue else { return }
            for block in blocks {
                let bType = block["type"]?.stringValue ?? ""
                if bType == "tool_use" {
                    let callId = block["id"]?.stringValue ?? UUID().uuidString
                    let name = block["name"]?.stringValue ?? "tool"
                    let input = block["input"]
                    let path = input?["file_path"]?.stringValue ?? input?["path"]?.stringValue ?? ""
                    let cmd = input?["command"]?.stringValue ?? ""
                    let lower = name.lowercased()
                    let isEdit = (lower == "edit" || lower == "write" || lower == "multiedit" || lower == "notebookedit")
                    let isCreate = (lower == "write")
                    let detail: String
                    if !cmd.isEmpty {
                        detail = String(cmd.replacingOccurrences(of: "\n", with: " ").prefix(48))
                    } else if !path.isEmpty {
                        detail = URL(fileURLWithPath: path).lastPathComponent
                    } else {
                        detail = name
                    }
                    let resolvedPaths = path.isEmpty ? [] : [resolvePath(path)]
                    let tool = ACPToolCallItem(
                        id: "claude-\(callId)",
                        name: mappedToolName(lower),
                        kind: isEdit ? (isCreate ? "write" : "edit") : (lower == "bash" ? "execute" : "read"),
                        title: name,
                        status: .inProgress,
                        detail: detail,
                        filePaths: resolvedPaths,
                        isMutatingFile: isEdit,
                        isCreatingFile: isCreate,
                        startedAt: Date(),
                        endedAt: nil,
                        rawArguments: !cmd.isEmpty ? cmd : path,
                        outputSummary: ""
                    )
                    onEvent(.toolCall(tool))
                    if isEdit, let p = resolvedPaths.first {
                        onEvent(.fileChanged(path: p, isCreated: isCreate))
                    }
                } else if bType == "text", let text = block["text"]?.stringValue, !text.isEmpty {
                    lock.lock()
                    let shouldEmit = !receivedPartialDeltas
                    if shouldEmit {
                        if !accumulatedText.isEmpty { accumulatedText += "\n\n" }
                        accumulatedText += text
                    }
                    lock.unlock()
                    if shouldEmit {
                        onEvent(.textDelta(text))
                    }
                }
            }

        case "user":
            // Tool results arrive inside user messages in Claude stream-json
            guard let blocks = msg["message"]?["content"]?.arrayValue else { return }
            for block in blocks where block["type"]?.stringValue == "tool_result" {
                guard let callId = block["tool_use_id"]?.stringValue else { continue }
                let isErr = block["is_error"]?.boolValue ?? false
                let outText = block["content"]?.stringValue ?? ""
                let tool = ACPToolCallItem(
                    id: "claude-\(callId)",
                    name: "",
                    kind: "",
                    title: "",
                    status: isErr ? .failed : .completed,
                    detail: "",
                    filePaths: [],
                    isMutatingFile: false,
                    isCreatingFile: false,
                    startedAt: Date(),
                    endedAt: Date(),
                    rawArguments: "",
                    outputSummary: String(outText.prefix(1500))
                )
                onEvent(.toolCall(tool))
            }

        case "result":
            let isErr = msg["is_error"]?.boolValue ?? false
            if isErr, let resText = msg["result"]?.stringValue, !resText.isEmpty {
                lock.lock()
                fatalError = resText
                lock.unlock()
            } else if let resText = msg["result"]?.stringValue, !resText.isEmpty {
                lock.lock()
                let isEmpty = accumulatedText.isEmpty
                if isEmpty { accumulatedText = resText }
                lock.unlock()
                if isEmpty {
                    onEvent(.textDelta(resText))
                }
            }
            if let u = msg["usage"] {
                let input = u["input_tokens"]?.intValue ?? 0
                let output = u["output_tokens"]?.intValue ?? 0
                let cached = u["cache_read_input_tokens"]?.intValue ?? 0
                let parsed = TurnUsage(
                    inputTokens: input,
                    outputTokens: output,
                    cachedReadTokens: cached,
                    thoughtTokens: 0,
                    totalTokens: input + output
                )
                lock.lock()
                usage = parsed
                lock.unlock()
            }

        default:
            break
        }
    }

    private func mappedToolName(_ lower: String) -> String {
        switch lower {
        case "bash": return "run_command"
        case "read": return "read_file"
        case "edit", "multiedit": return "edit_file"
        case "write": return "write_file"
        case "grep": return "grep_search"
        case "glob": return "find_by_name"
        case "websearch", "webfetch": return "search_web"
        default: return lower
        }
    }

    private func resolvePath(_ raw: String) -> String {
        if raw.hasPrefix("/") { return raw }
        return URL(fileURLWithPath: cwd).appendingPathComponent(raw).standardizedFileURL.path
    }
}

// MARK: - Internal Thread-Safe Stream Helpers

private final class NDJSONLineSplitter: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()

    func append(_ chunk: Data) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        buffer.append(chunk)
        var lines: [String] = []
        while let nl = buffer.firstRange(of: Data([0x0A])) {
            let lineData = buffer.subdata(in: buffer.startIndex..<nl.lowerBound)
            buffer.removeSubrange(buffer.startIndex..<nl.upperBound)
            if let str = String(data: lineData, encoding: .utf8), !str.isEmpty {
                lines.append(str)
            }
        }
        return lines
    }

    func flush() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        guard !buffer.isEmpty else { return [] }
        let str = String(data: buffer, encoding: .utf8) ?? ""
        buffer.removeAll()
        return str.isEmpty ? [] : [str]
    }
}

private final class LineAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private let limit = 128_000

    func append(_ chunk: Data) {
        lock.lock()
        data.append(chunk)
        if data.count > limit {
            data.removeFirst(data.count - limit)
        }
        lock.unlock()
    }

    func fullString() -> String {
        lock.lock()
        defer { lock.unlock() }
        return String(data: data, encoding: .utf8) ?? ""
    }

    func tail(maxChars: Int) -> String {
        let str = fullString().trimmingCharacters(in: .whitespacesAndNewlines)
        if str.count <= maxChars { return str }
        return String(str.suffix(maxChars))
    }
}
