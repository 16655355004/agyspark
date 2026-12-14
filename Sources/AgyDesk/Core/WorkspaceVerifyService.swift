import Foundation

struct ProjectRuleFile: Identifiable, Equatable, Sendable {
    let fileName: String
    let fullPath: String
    let exists: Bool

    var id: String { fullPath }
}

/// Auto-detects and executes project build/test verification commands (Auto-Verify Gate)
/// and manages project-level agent instruction files (`AGENTS.md`, `CLAUDE.md`, `GEMINI.md`).
enum WorkspaceVerifyService {
    static func detectDefaultCommand(cwd: String) -> String {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: cwd)

        if fm.fileExists(atPath: root.appendingPathComponent("Package.swift").path) {
            return "swift build"
        }
        let pkgJSON = root.appendingPathComponent("package.json")
        if fm.fileExists(atPath: pkgJSON.path),
           let data = try? Data(contentsOf: pkgJSON),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let scripts = obj["scripts"] as? [String: Any] {
            if scripts["typecheck"] != nil { return "npm run typecheck" }
            if scripts["build"] != nil { return "npm run build" }
            if scripts["test"] != nil { return "npm test" }
        }
        if fm.fileExists(atPath: root.appendingPathComponent("Cargo.toml").path) {
            return "cargo check"
        }
        if fm.fileExists(atPath: root.appendingPathComponent("go.mod").path) {
            return "go test ./..."
        }
        if fm.fileExists(atPath: root.appendingPathComponent("pyproject.toml").path)
            || fm.fileExists(atPath: root.appendingPathComponent("pytest.ini").path) {
            return "pytest -q"
        }
        return ""
    }

    static func runVerify(command: String, cwd: String, timeoutSeconds: TimeInterval = 90) async -> VerifyRunResult {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return VerifyRunResult(command: "", exitCode: 0, outputTail: "", durationSeconds: 0, ranAt: Date())
        }

        let start = Date()
        return await Task.detached(priority: .utility) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
            proc.arguments = ["-lc", trimmed]
            proc.currentDirectoryURL = URL(fileURLWithPath: cwd)
            proc.standardInput = FileHandle.nullDevice
            proc.environment = ProcessSupervisor.cleanAgyEnvironment()

            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = pipe

            let collector = VerifyOutputCollector(limit: 96_000)
            pipe.fileHandleForReading.readabilityHandler = { h in
                let d = h.availableData
                if d.isEmpty { h.readabilityHandler = nil; return }
                collector.append(d)
            }

            do {
                try proc.run()
            } catch {
                pipe.fileHandleForReading.readabilityHandler = nil
                return VerifyRunResult(
                    command: trimmed,
                    exitCode: -1,
                    outputTail: error.localizedDescription,
                    durationSeconds: Date().timeIntervalSince(start),
                    ranAt: Date()
                )
            }

            ProcessSupervisor.shared.register(proc)
            let timer = DispatchWorkItem {
                if proc.isRunning {
                    ProcessSupervisor.shared.terminate(proc, graceSeconds: 0.5)
                }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeoutSeconds, execute: timer)
            proc.waitUntilExit()
            timer.cancel()
            pipe.fileHandleForReading.readabilityHandler = nil
            ProcessSupervisor.shared.unregister(pid: proc.processIdentifier)

            return VerifyRunResult(
                command: trimmed,
                exitCode: proc.terminationStatus,
                outputTail: collector.tail(maxChars: 4000),
                durationSeconds: max(0.1, Date().timeIntervalSince(start)),
                ranAt: Date()
            )
        }.value
    }

    // MARK: - Project Rules Files (`AGENTS.md`, `CLAUDE.md`, `GEMINI.md`, `.cursorrules`)

    static let ruleCandidates = ["AGENTS.md", "CLAUDE.md", "GEMINI.md", ".cursorrules"]

    static func scanRuleFiles(cwd: String) -> [ProjectRuleFile] {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: cwd)
        return ruleCandidates.map { name in
            let full = root.appendingPathComponent(name).path
            return ProjectRuleFile(fileName: name, fullPath: full, exists: fm.fileExists(atPath: full))
        }
    }

    static func readRuleFile(at path: String) -> String {
        (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
    }

    static func saveRuleFile(_ content: String, to path: String) -> Bool {
        do {
            try content.write(toFile: path, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }
}

private final class VerifyOutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private let limit: Int

    init(limit: Int) { self.limit = limit }

    func append(_ chunk: Data) {
        lock.lock()
        data.append(chunk)
        if data.count > limit {
            data.removeFirst(data.count - limit)
        }
        lock.unlock()
    }

    func tail(maxChars: Int) -> String {
        lock.lock()
        let raw = String(data: data, encoding: .utf8) ?? ""
        lock.unlock()
        let cleaned = raw.replacingOccurrences(of: #"\u{001B}\[[0-9;]*[A-Za-z]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.count <= maxChars { return cleaned }
        return String(cleaned.suffix(maxChars))
    }
}
