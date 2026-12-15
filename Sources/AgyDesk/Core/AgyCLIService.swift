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

    static func deleteConversation(agyPath: String, sessionId: String) async -> Bool {
        let result = await ProcessRunner.run(
            executablePath: agyPath,
            arguments: ["conversations", "clean", "--yes", sessionId],
            timeout: 12
        )
        return result.exitCode == 0
    }

    static func compactConversation(agyPath: String, sessionId: String) async -> (ok: Bool, message: String) {
        let result = await ProcessRunner.run(
            executablePath: agyPath,
            arguments: ["conversations", "compact", sessionId],
            timeout: 30
        )
        let msg = (result.stdout.isEmpty ? result.stderr : result.stdout).trimmingCharacters(in: .whitespacesAndNewlines)
        return (result.exitCode == 0, msg)
    }

    /// Official zero-token quota query via `agy usage --json`.
    static func fetchUsage(agyPath: String) async -> AgyUsageReport? {
        let result = await ProcessRunner.run(
            executablePath: agyPath,
            arguments: ["usage", "--json"],
            timeout: 12
        )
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
        let cmd: String
        if let agyPath, !agyPath.isEmpty {
            cmd = "\(ProcessSupervisor.shellSingleQuote(agyPath)) acp --login"
        } else {
            cmd = "\"$HOME/.local/bin/agy\" acp --login"
        }
        // Escape backslashes, double quotes, and control newlines for AppleScript string literal safety
        let escaped = cmd
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
        let script = """
        tell application "Terminal"
            activate
            do script "\(escaped)"
        end tell
        """
        DispatchQueue.global(qos: .userInitiated).async {
            if let appleScript = NSAppleScript(source: script) {
                var err: NSDictionary?
                _ = appleScript.executeAndReturnError(&err)
            }
        }
    }

    /// Runs the official Antigravity CLI installer ONLY after explicit user confirmation.
    static func installCliWithUserConsent(
        onProgress: @escaping @Sendable (String) -> Void
    ) async -> Result<String, Error> {
        let result = await ProcessRunner.run(
            executablePath: "/bin/bash",
            arguments: ["-lc", officialCliInstallCommand],
            timeout: 90,
            stdoutLimit: 128_000,
            keepTail: true,
            combineOutput: true,
            onOutputChunk: { chunk in
                let str = String(decoding: chunk, as: UTF8.self)
                let cleaned = ProcessSupervisor.stripANSI(str)
                if let line = cleaned
                    .components(separatedBy: .newlines)
                    .map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) })
                    .filter({ !$0.isEmpty })
                    .last {
                    onProgress(String(line.prefix(96)))
                }
            }
        )

        if result.exitCode == 0, let path = locateAgyCli() {
            return .success(path)
        }
        let tail = ProcessSupervisor.stripANSI(result.stdout)
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .last ?? "安装失败（退出码 \(result.exitCode)）"
        return .failure(ACPClientError.launchFailed(String(tail.prefix(120))))
    }
}
