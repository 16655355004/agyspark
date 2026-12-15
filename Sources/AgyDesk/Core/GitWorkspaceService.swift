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
        async let porcelainTask = runGit(["-c", "core.quotepath=false", "status", "--porcelain=v1", "-uall"], cwd: cwd, timeout: 5)
        async let numstatHeadTask = runGit(["-c", "core.quotepath=false", "diff", "--numstat", "HEAD"], cwd: cwd, timeout: 5)

        let branchRes = await branchTask
        let branch = branchRes.exitCode == 0 ? branchRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let porcelain = (await porcelainTask).stdout
        let headStatRes = await numstatHeadTask
        let numstat: String
        if headStatRes.exitCode == 0 {
            numstat = headStatRes.stdout
        } else {
            // Unborn HEAD (fresh repo with 0 commits)
            numstat = (await runGit(["-c", "core.quotepath=false", "diff", "--numstat"], cwd: cwd, timeout: 5)).stdout
        }

        // Parse +add / -del counts per file
        var statsByPath: [String: (Int, Int)] = [:]
        for line in numstat.components(separatedBy: .newlines) {
            let cols = line.split(separator: "\t")
            guard cols.count >= 3 else { continue }
            let adds = Int(cols[0]) ?? 0
            let dels = Int(cols[1]) ?? 0
            let path = unquoteGitPath(String(cols[2]))
            statsByPath[path] = (adds, dels)
        }

        var changes: [GitFileChange] = []
        for rawLine in porcelain.components(separatedBy: .newlines) {
            guard rawLine.count >= 4 else { continue }
            let codeRaw = String(rawLine.prefix(2))
            let pathPart = String(rawLine.dropFirst(3))
            let finalPath: String
            if let arrowRange = pathPart.range(of: " -> ") {
                finalPath = unquoteGitPath(String(pathPart[arrowRange.upperBound...]))
            } else {
                finalPath = unquoteGitPath(pathPart)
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
            changes: changes
        )
    }

    /// Returns a unified diff for either a specific relative path or the entire working tree (including untracked previews).
    static func fetchUnifiedDiff(cwd: String, filePath: String? = nil, maxChars: Int = 60_000) async -> String {
        if let filePath, !filePath.isEmpty {
            let diffRes = await runGit(["-c", "core.quotepath=false", "diff", "HEAD", "--", filePath], cwd: cwd, timeout: 8)
            var tracked = diffRes.exitCode == 0 ? diffRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines) : ""
            if tracked.isEmpty && diffRes.exitCode != 0 {
                let fallback = await runGit(["-c", "core.quotepath=false", "diff", "--", filePath], cwd: cwd, timeout: 8)
                tracked = fallback.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if !tracked.isEmpty {
                return truncateDiff(tracked, maxChars: maxChars)
            }
            // Fallback for newly created untracked file: render safe UTF-8 pseudo-diff preview
            guard let fullURL = safeWorkspaceURL(cwd: cwd, relativePath: filePath) else { return "" }
            if let data = try? Data(contentsOf: fullURL) {
                let content = String(decoding: data.prefix(24_000), as: UTF8.self)
                let lines = content.components(separatedBy: .newlines).prefix(300)
                let body = lines.map { "+\($0)" }.joined(separator: "\n")
                return truncateDiff("--- /dev/null\n+++ b/\(filePath)\n@@ -0,0 +1,\(lines.count) @@\n\(body)", maxChars: maxChars)
            }
            return ""
        }

        let diffRes = await runGit(["-c", "core.quotepath=false", "diff", "HEAD"], cwd: cwd, timeout: 10)
        var combined: String
        if diffRes.exitCode == 0 {
            combined = diffRes.stdout
        } else {
            combined = (await runGit(["-c", "core.quotepath=false", "diff"], cwd: cwd, timeout: 10)).stdout
        }

        // Append compact summaries of untracked files so reviewer sees brand-new files too
        let untrackedRes = await runGit(["-c", "core.quotepath=false", "ls-files", "--others", "--exclude-standard"], cwd: cwd, timeout: 5)
        let untrackedFiles = untrackedRes.stdout
            .components(separatedBy: .newlines)
            .map { unquoteGitPath($0.trimmingCharacters(in: .newlines)) }
            .filter { !$0.isEmpty }
            .prefix(8)

        for relPath in untrackedFiles {
            guard let fullURL = safeWorkspaceURL(cwd: cwd, relativePath: relPath),
                  let attrs = try? FileManager.default.attributesOfItem(atPath: fullURL.path),
                  let size = (attrs[.size] as? NSNumber)?.intValue,
                  size <= 120_000,
                  let data = try? Data(contentsOf: fullURL) else {
                continue
            }
            let text = String(decoding: data, as: UTF8.self)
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
            createdAt: Date()
        )
    }

    /// Reverts a single file back to HEAD (or removes it ONLY when verified untracked & inside workspace).
    static func revertSingleFile(cwd: String, relativePath: String) async -> Bool {
        guard let targetURL = safeWorkspaceURL(cwd: cwd, relativePath: relativePath) else {
            return false
        }

        let checkTracked = await runGit(["ls-files", "--error-unmatch", "--", relativePath], cwd: cwd, timeout: 4)
        if checkTracked.exitCode == 0 {
            let res = await runGit(["checkout", "HEAD", "--", relativePath], cwd: cwd, timeout: 6)
            return res.exitCode == 0
        }

        // Explicitly confirm the file is untracked before deleting so transient git errors never delete tracked files
        let checkUntracked = await runGit(
            ["-c", "core.quotepath=false", "ls-files", "--others", "--exclude-standard", "--", relativePath],
            cwd: cwd,
            timeout: 4
        )
        guard checkUntracked.exitCode == 0,
              !checkUntracked.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        return (try? FileManager.default.removeItem(at: targetURL)) != nil
    }

    /// Restores tracked files to a saved checkpoint ref cleanly.
    static func restoreCheckpoint(cwd: String, checkpoint: GitCheckpoint) async -> Bool {
        let res = await runGit(["checkout", checkpoint.commitOrStashRef, "--", "."], cwd: cwd, timeout: 10)
        return res.exitCode == 0
    }

    // MARK: - Workspace File Indexing for `@file` Mention Autocomplete

    static func listWorkspaceFiles(cwd: String, limit: Int = 320) async -> [WorkspaceFileEntry] {
        // Fast path: git ls-files (tracked + untracked non-ignored)
        let gitRes = await runGit(["-c", "core.quotepath=false", "ls-files", "--cached", "--others", "--exclude-standard"], cwd: cwd, timeout: 4)
        if gitRes.exitCode == 0 && !gitRes.stdout.isEmpty {
            let lines = gitRes.stdout
                .components(separatedBy: .newlines)
                .map { unquoteGitPath($0.trimmingCharacters(in: .newlines)) }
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

    // MARK: - Helpers

    /// Ensures a relative path resolves strictly inside `cwd` (blocks `..` traversal and absolute paths).
    private static func safeWorkspaceURL(cwd: String, relativePath: String) -> URL? {
        guard !relativePath.isEmpty, !relativePath.hasPrefix("/") else { return nil }
        let rootURL = URL(fileURLWithPath: cwd).standardizedFileURL.resolvingSymlinksInPath()
        let candidate = rootURL.appendingPathComponent(relativePath).standardizedFileURL
        let rootPrefix = rootURL.path.hasSuffix("/") ? rootURL.path : rootURL.path + "/"
        guard candidate.path.hasPrefix(rootPrefix) else { return nil }
        return candidate
    }

    private static func unquoteGitPath(_ raw: String) -> String {
        if raw.hasPrefix("\""), raw.hasSuffix("\""), raw.count >= 2 {
            return String(raw.dropFirst().dropLast())
                .replacingOccurrences(of: "\\\"", with: "\"")
                .replacingOccurrences(of: "\\\\", with: "\\")
        }
        return raw
    }

    private static func runGit(_ arguments: [String], cwd: String, timeout: TimeInterval) async -> ProcessRunResult {
        await ProcessRunner.run(
            executablePath: "/usr/bin/git",
            arguments: arguments,
            cwd: cwd,
            timeout: timeout,
            stdoutLimit: 512_000,
            stderrLimit: 64_000,
            keepTail: false
        )
    }

    private static func truncateDiff(_ text: String, maxChars: Int) -> String {
        if text.count <= maxChars { return text }
        return String(text.prefix(maxChars)) + "\n\n... [Diff 已截断，共 \(text.count) 字符]"
    }
}
