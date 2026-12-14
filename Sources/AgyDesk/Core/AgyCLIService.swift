import AppKit
import Foundation

/// Strictly compliant wrappers around official public `agy` CLI subcommands.
/// Never reads private credentials/tokens or undocumented local ports.
enum AgyCLIService {
    static let officialDownloadURL = URL(string: "https://antigravity.google/download/")!
    static let officialCliInstallCommand = "curl -fsSL https://antigravity.google/cli/install.sh | bash"

    static func locateAgyCli() -> String? {
        let fm = FileManager.default
        let home = NSHomeDirectory()
        let fixedCandidates = [
            "\(home)/.local/bin/agy",
            "/opt/homebrew/bin/agy",
            "/usr/local/bin/agy"
        ]
        if let hit = fixedCandidates.first(where: { fm.isExecutableFile(atPath: $0) }) {
            return hit
        }
        if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
            for dir in pathEnv.split(separator: ":") {
                let candidate = "\(dir)/agy"
                if fm.isExecutableFile(atPath: candidate) {
                    return candidate
                }
            }
        }
        return nil
    }

    static func checkVersion(agyPath: String) async -> String? {
        let result = await runSimpleCLI(binaryPath: agyPath, arguments: ["--version"], timeout: 6)
        guard result.exitCode == 0 else { return nil }
        let trimmed = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func deleteConversation(agyPath: String, sessionId: String) async -> Bool {
        let result = await runSimpleCLI(
            binaryPath: agyPath,
            arguments: ["conversations", "clean", "--yes", sessionId],
            timeout: 12
        )
        return result.exitCode == 0
    }

    static func compactConversation(agyPath: String, sessionId: String) async -> (ok: Bool, message: String) {
        let result = await runSimpleCLI(
            binaryPath: agyPath,
            arguments: ["conversations", "compact", sessionId],
            timeout: 30
        )
        let msg = (result.stdout.isEmpty ? result.stderr : result.stdout).trimmingCharacters(in: .whitespacesAndNewlines)
        return (result.exitCode == 0, msg)
    }

    /// Official zero-token quota query via `agy usage --json`.
    static func fetchUsage(agyPath: String) async -> AgyUsageReport? {
        let result = await runSimpleCLI(binaryPath: agyPath, arguments: ["usage", "--json"], timeout: 12)
        guard result.exitCode == 0,
              let data = result.stdout.data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cmd = raw["command"] as? [String: Any],
              let cmdData = cmd["data"] as? [String: Any],
              let rawGroups = cmdData["groups"] as? [[String: Any]] else {
            return nil
        }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]

        let groups: [AgyQuotaGroup] = rawGroups.compactMap { g in
            guard let name = g["name"] as? String else { return nil }
            let rawBuckets = g["buckets"] as? [[String: Any]] ?? []
            let buckets: [AgyQuotaBucket] = rawBuckets.compactMap { b in
                guard let id = b["id"] as? String,
                      let window = b["window"] as? String else { return nil }
                let fraction = (b["remaining_fraction"] as? NSNumber)?.doubleValue ?? 1.0
                let resetStr = b["reset_time"] as? String ?? ""
                let resetDate = iso.date(from: resetStr)
                return AgyQuotaBucket(
                    id: id,
                    name: (b["name"] as? String) ?? window,
                    window: window,
                    remainingFraction: fraction,
                    resetDate: resetDate
                )
            }
            return AgyQuotaGroup(id: name, name: name, buckets: buckets)
        }

        guard !groups.isEmpty else { return nil }
        return AgyUsageReport(groups: groups, fetchedAt: Date())
    }

    @MainActor
    static func openTerminalForLogin(agyPath: String?) {
        let cmd = agyPath.map { "\($0) acp --login" } ?? "$HOME/.local/bin/agy acp --login"
        let escaped = cmd.replacingOccurrences(of: "\"", with: "\\\"")
        let script = """
        tell application "Terminal"
            activate
            do script "\(escaped)"
        end tell
        """
        if let appleScript = NSAppleScript(source: script) {
            var err: NSDictionary?
            appleScript.executeAndReturnError(&err)
        }
    }

    /// Runs the official Antigravity CLI installer ONLY after explicit user confirmation.
    static func installCliWithUserConsent(
        onProgress: @escaping @Sendable (String) -> Void
    ) async -> Result<String, Error> {
        await Task.detached(priority: .utility) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/bash")
            proc.arguments = ["-lc", officialCliInstallCommand]
            proc.standardInput = FileHandle.nullDevice
            proc.environment = ProcessSupervisor.cleanAgyEnvironment()

            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = pipe

            let collector = SimpleOutputCollector()
            pipe.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if chunk.isEmpty {
                    handle.readabilityHandler = nil
                    return
                }
                collector.append(chunk)
                if let str = String(data: chunk, encoding: .utf8) {
                    let cleaned = stripANSI(str)
                    if let line = cleaned
                        .components(separatedBy: .newlines)
                        .map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) })
                        .filter({ !$0.isEmpty })
                        .last {
                        onProgress(String(line.prefix(96)))
                    }
                }
            }

            do {
                try proc.run()
            } catch {
                pipe.fileHandleForReading.readabilityHandler = nil
                return .failure(error)
            }

            ProcessSupervisor.shared.register(proc)
            let timeoutItem = DispatchWorkItem {
                if proc.isRunning {
                    ProcessSupervisor.shared.terminate(proc, graceSeconds: 0.5)
                }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 90, execute: timeoutItem)

            proc.waitUntilExit()
            timeoutItem.cancel()
            pipe.fileHandleForReading.readabilityHandler = nil
            ProcessSupervisor.shared.unregister(pid: proc.processIdentifier)

            if proc.terminationStatus == 0, let path = locateAgyCli() {
                return .success(path)
            }
            let tail = stripANSI(collector.string())
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .last ?? "安装失败（退出码 \(proc.terminationStatus)）"
            return .failure(ACPClientError.launchFailed(String(tail.prefix(120))))
        }.value
    }

    private struct CLIResult: Sendable {
        let exitCode: Int32
        let stdout: String
        let stderr: String
    }

    private static func runSimpleCLI(binaryPath: String, arguments: [String], timeout: TimeInterval) async -> CLIResult {
        await Task.detached(priority: .utility) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: binaryPath)
            proc.arguments = arguments
            proc.standardInput = FileHandle.nullDevice
            proc.environment = ProcessSupervisor.cleanAgyEnvironment()

            let outPipe = Pipe()
            let errPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = errPipe

            let outCollector = SimpleOutputCollector()
            let errCollector = SimpleOutputCollector()

            outPipe.fileHandleForReading.readabilityHandler = { h in
                let d = h.availableData
                if d.isEmpty { h.readabilityHandler = nil; return }
                outCollector.append(d)
            }
            errPipe.fileHandleForReading.readabilityHandler = { h in
                let d = h.availableData
                if d.isEmpty { h.readabilityHandler = nil; return }
                errCollector.append(d)
            }

            do {
                try proc.run()
            } catch {
                outPipe.fileHandleForReading.readabilityHandler = nil
                errPipe.fileHandleForReading.readabilityHandler = nil
                return CLIResult(exitCode: -1, stdout: "", stderr: error.localizedDescription)
            }

            ProcessSupervisor.shared.register(proc)
            let timeoutItem = DispatchWorkItem {
                if proc.isRunning {
                    ProcessSupervisor.shared.terminate(proc, graceSeconds: 0.4)
                }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: timeoutItem)

            proc.waitUntilExit()
            timeoutItem.cancel()
            outPipe.fileHandleForReading.readabilityHandler = nil
            errPipe.fileHandleForReading.readabilityHandler = nil
            ProcessSupervisor.shared.unregister(pid: proc.processIdentifier)

            return CLIResult(
                exitCode: proc.terminationStatus,
                stdout: outCollector.string(),
                stderr: errCollector.string()
            )
        }.value
    }

    private static func stripANSI(_ raw: String) -> String {
        raw.replacingOccurrences(of: #"\u{001B}\[[0-9;]*[A-Za-z]"#, with: "", options: .regularExpression)
    }
}

private final class SimpleOutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.lock()
        if data.count < 512_000 {
            data.append(chunk)
        }
        lock.unlock()
    }

    func string() -> String {
        lock.lock()
        defer { lock.unlock() }
        return String(data: data, encoding: .utf8) ?? ""
    }
}
