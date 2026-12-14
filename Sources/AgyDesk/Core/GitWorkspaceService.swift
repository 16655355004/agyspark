import Foundation

/// Lightweight, non-intrusive Git & workspace file service powering:
/// - Inline Git Diff Inspector
/// - Automatic Git Diff extraction for Multi-Agent Code Review
/// - Non-destructive Git Checkpoints & One-Click File/Workspace Rollback
/// - Fast `@file` fuzzy workspace file indexing
enum GitWorkspaceService {
    // MARK: - Git Status & Diff

    static func fetchStatus(cwd: String) async -> GitWorkspaceStatus {
        let isRepoRes = await runGit(["rev-parse", "--is-inside-work-tree"], cwd: cwd, timeout: 4)
        guard isRepoRes.exitCode == 0,
              isRepoRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "true" else {
            return .empty
        }

        async let branchTask = runGit(["rev-parse", "--abbrev-ref", "HEAD"], cwd: cwd, timeout: 4)
        async let porcelainTask = runGit(["status", "--porcelain=v1", "-uall"], cwd: cwd, timeout: 5)
        async let numstatTask = runGit(["diff", "--numstat", "HEAD"], cwd: cwd, timeout: 5)

        let branch = (await branchTask).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let porcelain = (await porcelainTask).stdout
        let numstat = (await numstatTask).stdout

        // Parse +add / -del counts per file
        var statsByPath: [String: (Int, Int)] = [:]
        for line in numstat.components(separatedBy: .newlines) {
            let cols = line.split(separator: "\t")
            guard cols.count >= 3 else { continue }
            let adds = Int(cols[0]) ?? 0
            let dels = Int(cols[1]) ?? 0
            let path = String(cols[2])
            statsByPath[path] = (adds, dels)
        }

        var changes: [GitFileChange] = []
        for rawLine in porcelain.components(separatedBy: .newlines) {
            guard rawLine.count >= 4 else { continue }
            let codeRaw = String(rawLine.prefix(2))
            let pathPart = String(rawLine.dropFirst(3)).trimmingCharacters(in: .whitespaces)
            // Handle rename syntax "old -> new"
            let finalPath: String
            if let arrowRange = pathPart.range(of: " -> ") {
                finalPath = String(pathPart[arrowRange.upperBound...])
            } else {
                finalPath = pathPart.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            }
            guard !finalPath.isEmpty else { continue }

            let code: String
            if codeRaw == "??" {
                code = "??"
            } else if codeRaw.contains("D") {
                code = "D"
            } else if codeRaw.contains("A") {
                code = "A"
            } else if codeRaw.contains("R") {
                code = "R"
            } else {
                code = "M"
            }

            let stat = statsByPath[finalPath] ?? (0, 0)
            changes.append(GitFileChange(
                path: finalPath,
                statusCode: code,
                additions: stat.0,
                deletions: stat.1
            ))
        }

        return GitWorkspaceStatus(
            isGitRepo: true,
            branchName: branch.isEmpty ? "HEAD" : branch,
            changes: changes,
            updatedAt: Date()
        )
    }

    /// Returns a unified diff for either a specific relative path or the entire working tree (including untracked previews).
    static func fetchUnifiedDiff(cwd: String, filePath: String? = nil, maxChars: Int = 60_000) async -> String {
        if let filePath, !filePath.isEmpty {
            let diffRes = await runGit(["diff", "HEAD", "--", filePath], cwd: cwd, timeout: 8)
            let tracked = diffRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            if !tracked.isEmpty {
                return truncateDiff(tracked, maxChars: maxChars)
            }
            // Fallback for newly created untracked file: render pseudo-diff preview
            let fullURL = URL(fileURLWithPath: cwd).appendingPathComponent(filePath)
            if let data = try? Data(contentsOf: fullURL),
               let content = String(data: data.prefix(24_000), encoding: .utf8) {
                let lines = content.components(separatedBy: .newlines).prefix(300)
                let body = lines.map { "+\($0)" }.joined(separator: "\n")
                return truncateDiff("--- /dev/null\n+++ b/\(filePath)\n@@ -0,0 +1,\(lines.count) @@\n\(body)", maxChars: maxChars)
            }
            return ""
        }

        let diffRes = await runGit(["diff", "HEAD"], cwd: cwd, timeout: 10)
        var combined = diffRes.stdout

        // Append compact summaries of untracked files so reviewer sees brand-new files too
        let untrackedRes = await runGit(["ls-files", "--others", "--exclude-standard"], cwd: cwd, timeout: 5)
        let untrackedFiles = untrackedRes.stdout
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .prefix(8)

        for relPath in untrackedFiles {
            let fullURL = URL(fileURLWithPath: cwd).appendingPathComponent(relPath)
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: fullURL.path),
                  let size = (attrs[.size] as? NSNumber)?.intValue,
                  size <= 120_000,
                  let data = try? Data(contentsOf: fullURL),
                  let text = String(data: data, encoding: .utf8) else {
                continue
            }
            let lines = text.components(separatedBy: .newlines).prefix(160)
            let body = lines.map { "+\($0)" }.joined(separator: "\n")
            combined += "\n--- /dev/null\n+++ b/\(relPath)\n@@ -0,0 +1,\(lines.count) @@\n\(body)\n"
        }

        return truncateDiff(combined.trimmingCharacters(in: .whitespacesAndNewlines), maxChars: maxChars)
    }

    // MARK: - Non-Destructive Checkpoints & Rollback

    /// Creates a non-destructive checkpoint snapshot without modifying the current working tree.
    /// Uses `git stash create` when dirty (falls back to current HEAD hash when clean).
    static func createCheckpoint(cwd: String, label: String) async -> GitCheckpoint? {
        let status = await fetchStatus(cwd: cwd)
        guard status.isGitRepo else { return nil }

        let stashCreate = await runGit(["stash", "create", "AGYSpark checkpoint: \(label)"], cwd: cwd, timeout: 6)
        var ref = stashCreate.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        if ref.isEmpty {
            let headRes = await runGit(["rev-parse", "--short", "HEAD"], cwd: cwd, timeout: 4)
            ref = headRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !ref.isEmpty else { return nil }

        return GitCheckpoint(
            id: UUID(),
            label: label,
            commitOrStashRef: ref,
            branchName: status.branchName,
            createdAt: Date(),
            changedFileCount: status.changes.count
        )
    }

    /// Reverts a single file back to HEAD (or removes it if untracked).
    static func revertSingleFile(cwd: String, relativePath: String) async -> Bool {
        let checkTracked = await runGit(["ls-files", "--error-unmatch", "--", relativePath], cwd: cwd, timeout: 4)
        if checkTracked.exitCode == 0 {
            let res = await runGit(["checkout", "HEAD", "--", relativePath], cwd: cwd, timeout: 6)
            return res.exitCode == 0
        } else {
            let url = URL(fileURLWithPath: cwd).appendingPathComponent(relativePath)
            return (try? FileManager.default.removeItem(at: url)) != nil
        }
    }

    /// Restores tracked files to a saved checkpoint ref cleanly.
    static func restoreCheckpoint(cwd: String, checkpoint: GitCheckpoint) async -> Bool {
        let res = await runGit(["checkout", checkpoint.commitOrStashRef, "--", "."], cwd: cwd, timeout: 10)
        return res.exitCode == 0
    }

    // MARK: - Workspace File Indexing for `@file` Mention Autocomplete

    static func listWorkspaceFiles(cwd: String, limit: Int = 320) async -> [WorkspaceFileEntry] {
        // Fast path: git ls-files (tracked + untracked non-ignored)
        let gitRes = await runGit(["ls-files", "--cached", "--others", "--exclude-standard"], cwd: cwd, timeout: 4)
        if gitRes.exitCode == 0 && !gitRes.stdout.isEmpty {
            let lines = gitRes.stdout
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .prefix(limit)
            return lines.map { rel in
                WorkspaceFileEntry(
                    relativePath: rel,
                    fullPath: URL(fileURLWithPath: cwd).appendingPathComponent(rel).path
                )
            }
        }

        // Fallback: bounded FileManager traversal
        return await Task.detached(priority: .utility) {
            let rootURL = URL(fileURLWithPath: cwd).standardizedFileURL
            let ignoredDirs: Set<String> = [
                ".git", ".build", "node_modules", "DerivedData", ".swiftpm",
                "dist", "build", "target", ".next", "__pycache__", ".venv", "Pods"
            ]
            var entries: [WorkspaceFileEntry] = []
            let fm = FileManager.default
            guard let enumerator = fm.enumerator(
                at: rootURL,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else {
                return []
            }

            while let next = enumerator.nextObject() as? URL {
                let name = next.lastPathComponent
                if ignoredDirs.contains(name) {
                    enumerator.skipDescendants()
                    continue
                }
                let isDir = (try? next.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if !isDir {
                    let full = next.standardizedFileURL.path
                    let rel = full.hasPrefix(rootURL.path + "/")
                        ? String(full.dropFirst(rootURL.path.count + 1))
                        : name
                    entries.append(WorkspaceFileEntry(relativePath: rel, fullPath: full))
                    if entries.count >= limit { break }
                }
            }
            return entries.sorted { $0.relativePath < $1.relativePath }
        }.value
    }

    // MARK: - Subprocess Helper

    private struct GitResult: Sendable {
        let exitCode: Int32
        let stdout: String
        let stderr: String
    }

    private static func runGit(_ arguments: [String], cwd: String, timeout: TimeInterval) async -> GitResult {
        await Task.detached(priority: .utility) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            proc.arguments = arguments
            proc.currentDirectoryURL = URL(fileURLWithPath: cwd)
            proc.standardInput = FileHandle.nullDevice
            proc.environment = ProcessSupervisor.cleanAgyEnvironment()

            let outPipe = Pipe()
            let errPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = errPipe

            let outCollector = GitOutputBuffer(limit: 512_000)
            let errCollector = GitOutputBuffer(limit: 64_000)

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
                return GitResult(exitCode: -1, stdout: "", stderr: error.localizedDescription)
            }

            ProcessSupervisor.shared.register(proc)
            let timer = DispatchWorkItem {
                if proc.isRunning {
                    ProcessSupervisor.shared.terminate(proc, graceSeconds: 0.3)
                }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: timer)
            proc.waitUntilExit()
            timer.cancel()
            outPipe.fileHandleForReading.readabilityHandler = nil
            errPipe.fileHandleForReading.readabilityHandler = nil
            ProcessSupervisor.shared.unregister(pid: proc.processIdentifier)

            return GitResult(
                exitCode: proc.terminationStatus,
                stdout: outCollector.string(),
                stderr: errCollector.string()
            )
        }.value
    }

    private static func truncateDiff(_ text: String, maxChars: Int) -> String {
        if text.count <= maxChars { return text }
        return String(text.prefix(maxChars)) + "\n\n... [Diff 已截断，共 \(text.count) 字符]"
    }
}

private final class GitOutputBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private let limit: Int

    init(limit: Int) {
        self.limit = limit
    }

    func append(_ chunk: Data) {
        lock.lock()
        if data.count < limit {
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
