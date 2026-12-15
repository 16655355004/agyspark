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
            return VerifyRunResult(command: "", exitCode: 0, outputTail: "", durationSeconds: 0)
        }

        let start = Date()
        let result = await ProcessRunner.run(
            executablePath: "/bin/zsh",
            arguments: ["-lc", trimmed],
            cwd: cwd,
            timeout: timeoutSeconds,
            stdoutLimit: 96_000,
            keepTail: true,
            combineOutput: true
        )

        let cleaned = ProcessSupervisor.stripANSI(result.stdout)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let tail = cleaned.count <= 4000 ? cleaned : String(cleaned.suffix(4000))

        return VerifyRunResult(
            command: trimmed,
            exitCode: result.exitCode,
            outputTail: tail,
            durationSeconds: max(0.1, Date().timeIntervalSince(start))
        )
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

    static func readRuleFileAsync(at path: String) async -> String {
        await Task.detached(priority: .utility) {
            (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        }.value
    }

    static func saveRuleFileAsync(_ content: String, to path: String) async -> Bool {
        await Task.detached(priority: .utility) {
            do {
                try content.write(toFile: path, atomically: true, encoding: .utf8)
                return true
            } catch {
                return false
            }
        }.value
    }
}
