import Darwin
import Foundation

/// Centralized child-process supervisor, signal guard, and unified async subprocess runner.
/// Guarantees zero zombie processes on cancellation/quit, SIGPIPE crash protection,
/// proper pipe EOF draining, and UTF-8-safe bounded output buffers.
final class ProcessSupervisor: @unchecked Sendable {
    static let shared = ProcessSupervisor()

    private let lock = NSLock()
    private var processes: [Int32: Process] = [:]

    private init() {}

    /// Prevents broken-pipe writes to crashed child processes from terminating the app via SIGPIPE.
    static func installSignalGuards() {
        _ = Darwin.signal(SIGPIPE, SIG_IGN)
    }

    func register(_ process: Process) {
        let pid = process.processIdentifier
        guard pid > 0 else { return }
        lock.lock()
        processes[pid] = process
        lock.unlock()
    }

    func unregister(pid: Int32) {
        guard pid > 0 else { return }
        lock.lock()
        processes.removeValue(forKey: pid)
        lock.unlock()
    }

    func terminate(_ process: Process, graceSeconds: TimeInterval = 1.2) {
        let pid = process.processIdentifier
        guard pid > 0 else { return }

        if process.isRunning {
            process.terminate()
        }

        let deadline = Date().addingTimeInterval(graceSeconds)
        while process.isRunning && Date() < deadline {
            usleep(40_000)
        }

        if process.isRunning {
            _ = Darwin.kill(pid, SIGKILL)
        }
        unregister(pid: pid)
    }

    /// Synchronous cleanup invoked on `applicationWillTerminate`.
    func terminateAllSync() {
        lock.lock()
        let snapshot = Array(processes.values)
        processes.removeAll()
        lock.unlock()

        for proc in snapshot where proc.isRunning {
            proc.terminate()
        }

        let deadline = Date().addingTimeInterval(0.8)
        while snapshot.contains(where: \.isRunning) && Date() < deadline {
            usleep(30_000)
        }

        for proc in snapshot where proc.isRunning {
            let pid = proc.processIdentifier
            if pid > 0 {
                _ = Darwin.kill(pid, SIGKILL)
            }
        }
    }

    /// Builds a clean environment for official `agy` CLI subprocesses:
    /// - Ensures standard user/Homebrew bin directories are in PATH.
    /// - Strips unrelated IDE session variables so `agy` operates cleanly on its own.
    static func cleanAgyEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let home = NSHomeDirectory()
        let extraPaths = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        if let existing = env["PATH"], !existing.isEmpty {
            env["PATH"] = "\(extraPaths):\(existing)"
        } else {
            env["PATH"] = extraPaths
        }
        env.removeValue(forKey: "ANTIGRAVITY_LS_ADDRESS")
        env.removeValue(forKey: "ANTIGRAVITY_CSRF_TOKEN")
        env.removeValue(forKey: "ANTIGRAVITY_EDITOR_PID")
        env["NO_COLOR"] = "1"
        return env
    }

    /// Removes ANSI escape sequences safely from CLI output.
    static func stripANSI(_ text: String) -> String {
        text.replacingOccurrences(of: #"\u{001B}\[[0-9;]*[A-Za-z]"#, with: "", options: .regularExpression)
    }

    /// Properly shell-quotes an argument using POSIX single quotes.
    static func shellSingleQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
    }
}

// MARK: - Unified Non-Blocking Subprocess Runner

struct ProcessRunResult: Sendable {
    let exitCode: Int32
    let stdout: String
    let stderr: String
}

enum ProcessRunner {
    static func run(
        executablePath: String,
        arguments: [String],
        cwd: String? = nil,
        environment: [String: String]? = nil,
        timeout: TimeInterval = 30,
        stdoutLimit: Int = 512_000,
        stderrLimit: Int = 64_000,
        keepTail: Bool = false,
        combineOutput: Bool = false,
        onOutputChunk: (@Sendable (Data) -> Void)? = nil
    ) async -> ProcessRunResult {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executablePath)
        proc.arguments = arguments
        if let cwd {
            proc.currentDirectoryURL = URL(fileURLWithPath: cwd)
        }
        proc.standardInput = FileHandle.nullDevice
        proc.environment = environment ?? ProcessSupervisor.cleanAgyEnvironment()

        let outPipe = Pipe()
        let errPipe = combineOutput ? nil : Pipe()
        proc.standardOutput = outPipe
        proc.standardError = combineOutput ? outPipe : errPipe

        let outCollector = LockedByteBuffer(limit: stdoutLimit, keepTail: keepTail)
        let errCollector = LockedByteBuffer(limit: stderrLimit, keepTail: true)

        let eofGroup = DispatchGroup()
        eofGroup.enter()
        let outDoneFlag = LockedOnceFlag()
        outPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                if outDoneFlag.markOnce() { eofGroup.leave() }
                return
            }
            outCollector.append(chunk)
            onOutputChunk?(chunk)
        }

        let errDoneFlag = LockedOnceFlag()
        if let errPipe {
            eofGroup.enter()
            errPipe.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if chunk.isEmpty {
                    handle.readabilityHandler = nil
                    if errDoneFlag.markOnce() { eofGroup.leave() }
                    return
                }
                errCollector.append(chunk)
            }
        }

        let cancelOnTaskCancel: @Sendable () -> Void = {
            if proc.isRunning {
                DispatchQueue.global(qos: .utility).async {
                    ProcessSupervisor.shared.terminate(proc, graceSeconds: 0.4)
                }
            }
        }

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let timeoutTask = Task {
                    try? await Task.sleep(for: .seconds(timeout))
                    guard !Task.isCancelled else { return }
                    if proc.isRunning {
                        ProcessSupervisor.shared.terminate(proc, graceSeconds: 0.4)
                    }
                }

                proc.terminationHandler = { finished in
                    timeoutTask.cancel()
                    ProcessSupervisor.shared.unregister(pid: finished.processIdentifier)
                    // Wait briefly for kernel pipe buffers to deliver EOF before detaching handlers
                    DispatchQueue.global(qos: .utility).async {
                        _ = eofGroup.wait(timeout: .now() + 0.25)
                        outPipe.fileHandleForReading.readabilityHandler = nil
                        errPipe?.fileHandleForReading.readabilityHandler = nil
                        if outDoneFlag.markOnce() { eofGroup.leave() }
                        if errPipe != nil, errDoneFlag.markOnce() { eofGroup.leave() }

                        continuation.resume(returning: ProcessRunResult(
                            exitCode: finished.terminationStatus,
                            stdout: outCollector.utf8String(),
                            stderr: errCollector.utf8String()
                        ))
                    }
                }

                do {
                    try proc.run()
                } catch {
                    timeoutTask.cancel()
                    proc.terminationHandler = nil
                    outPipe.fileHandleForReading.readabilityHandler = nil
                    errPipe?.fileHandleForReading.readabilityHandler = nil
                    if outDoneFlag.markOnce() { eofGroup.leave() }
                    if errPipe != nil, errDoneFlag.markOnce() { eofGroup.leave() }
                    continuation.resume(returning: ProcessRunResult(
                        exitCode: -1,
                        stdout: "",
                        stderr: error.localizedDescription
                    ))
                    return
                }

                ProcessSupervisor.shared.register(proc)
            }
        } onCancel: {
            cancelOnTaskCancel()
        }
    }
}

// MARK: - Shared Thread-Safe Stream Buffers (UTF-8 Safe & Bounded)

final class LockedOnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var triggered = false

    func markOnce() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if triggered { return false }
        triggered = true
        return true
    }
}

final class LockedByteBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private let limit: Int
    private let keepTail: Bool

    init(limit: Int = 128_000, keepTail: Bool = true) {
        self.limit = limit
        self.keepTail = keepTail
    }

    func append(_ chunk: Data) {
        lock.lock()
        if keepTail {
            data.append(chunk)
            if data.count > limit {
                data.removeFirst(data.count - limit)
            }
        } else if data.count < limit {
            let remaining = limit - data.count
            data.append(chunk.prefix(remaining))
        }
        lock.unlock()
    }

    func clear() {
        lock.lock()
        data.removeAll(keepingCapacity: false)
        lock.unlock()
    }

    /// Decodes UTF-8 lossily so truncating mid-character never drops the entire string.
    func utf8String() -> String {
        lock.lock()
        let copy = data
        lock.unlock()
        return String(decoding: copy, as: UTF8.self)
    }

    func tail(maxChars: Int, stripANSI: Bool = false) -> String {
        var str = utf8String()
        if stripANSI {
            str = ProcessSupervisor.stripANSI(str)
        }
        str = str.trimmingCharacters(in: .whitespacesAndNewlines)
        if str.count <= maxChars { return str }
        return String(str.suffix(maxChars))
    }
}

final class SharedNDJSONSplitter: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()
    private let maxBufferBytes: Int

    init(maxBufferBytes: Int = 4 * 1024 * 1024) {
        self.maxBufferBytes = maxBufferBytes
    }

    func append(_ chunk: Data) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        buffer.append(chunk)

        var lines: [String] = []
        var scanStart = buffer.startIndex
        while let nl = buffer[scanStart...].firstIndex(of: 0x0A) {
            let slice = buffer[scanStart..<nl]
            if !slice.isEmpty {
                let line = String(decoding: slice, as: UTF8.self)
                if !line.isEmpty {
                    lines.append(line)
                }
            }
            scanStart = buffer.index(after: nl)
        }

        if scanStart > buffer.startIndex {
            buffer.removeSubrange(buffer.startIndex..<scanStart)
        }

        if buffer.count > maxBufferBytes {
            buffer.removeFirst(buffer.count - maxBufferBytes)
        }
        return lines
    }

    func flush() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        guard !buffer.isEmpty else { return [] }
        let str = String(decoding: buffer, as: UTF8.self)
        buffer.removeAll(keepingCapacity: false)
        return str.isEmpty ? [] : [str]
    }
}
