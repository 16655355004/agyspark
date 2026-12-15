import Darwin
import Foundation

@_silgen_name("flock")
private func posixFlock(_ fd: Int32, _ operation: Int32) -> Int32

/// Zero-intrusion bridge to NotchIsland's public status schema:
/// `~/Library/Application Support/NotchIsland/agy_status.json`
/// Uses POSIX advisory `flock` on `agy_status.lock` + atomic `rename()` so concurrent writes
/// from `agy_status_hook.py` and `AgyDesk` never corrupt or clobber each other.
actor NotchIslandBridge {
    enum SessionState: String, Sendable {
        case running
        case needsApproval = "needs_approval"
        case completed
        case error
        case canceled
    }

    enum AlertKind: String, Sendable {
        case success
        case approval
        case error
    }

    struct ChangedFileDTO: Codable, Sendable {
        let path: String
        let editCount: Int
        let isCreated: Bool
    }

    struct SyncPayload: Sendable {
        let sessionId: String
        let workspace: String
        let cwd: String
        let model: String
        let thoughtLevel: String
        let executionMode: String
        let sandboxEnabled: Bool
        let contextUsed: Int
        let contextSize: Int
        let changedFiles: [ChangedFileDTO]
        let title: String
        let status: SessionState
        let focus: String
        let lastTool: String
        let lastError: String
        let startedAt: TimeInterval
        let alertKind: AlertKind?
        let alertTitle: String?
        let alertSubtitle: String?
    }

    private let stateDir: URL
    private let stateFile: URL
    private let lockFile: URL
    private var isEnabled: Bool = true
    private var lastRunningWriteAt: Date = .distantPast

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        self.stateDir = appSupport.appendingPathComponent("NotchIsland", isDirectory: true)
        self.stateFile = stateDir.appendingPathComponent("agy_status.json")
        self.lockFile = stateDir.appendingPathComponent("agy_status.lock")
    }

    var isNotchIslandDetected: Bool {
        FileManager.default.fileExists(atPath: stateDir.path)
            || FileManager.default.fileExists(atPath: "/Applications/NotchIsland.app")
            || FileManager.default.fileExists(atPath: "\(NSHomeDirectory())/Applications/NotchIsland.app")
    }

    func setEnabled(_ enabled: Bool) {
        self.isEnabled = enabled
    }

    func sync(_ payload: SyncPayload) {
        guard isEnabled, !payload.sessionId.isEmpty else { return }

        // Debounce rapid intermediate `running` updates while writing state transitions immediately
        let now = Date()
        if payload.status == .running && payload.alertKind == nil {
            if now.timeIntervalSince(lastRunningWriteAt) < 0.35 {
                return
            }
            lastRunningWriteAt = now
        }

        guard isNotchIslandDetected else { return }

        do {
            try FileManager.default.createDirectory(at: stateDir, withIntermediateDirectories: true)
        } catch {
            return
        }

        let lockFD = Darwin.open(lockFile.path, O_CREAT | O_RDWR, 0o600)
        if lockFD >= 0 {
            _ = posixFlock(lockFD, LOCK_EX)
        }
        defer {
            if lockFD >= 0 {
                _ = posixFlock(lockFD, LOCK_UN)
                Darwin.close(lockFD)
            }
        }

        var root: [String: Any] = [
            "sessions": [String: Any](),
            "updatedAt": now.timeIntervalSince1970
        ]
        if let existingData = try? Data(contentsOf: stateFile),
           let existingObj = try? JSONSerialization.jsonObject(with: existingData) as? [String: Any] {
            root = existingObj
        }

        var sessions = (root["sessions"] as? [String: [String: Any]]) ?? [:]
        var entry = sessions[payload.sessionId] ?? [:]

        let nowTs = now.timeIntervalSince1970
        entry["id"] = payload.sessionId
        entry["source"] = "agyspark"
        entry["workspace"] = payload.workspace.isEmpty ? "AGYSpark" : payload.workspace
        if !payload.cwd.isEmpty {
            entry["cwd"] = payload.cwd
        }
        if !payload.model.isEmpty {
            entry["model"] = payload.model
        }
        if !payload.thoughtLevel.isEmpty {
            entry["thoughtLevel"] = payload.thoughtLevel
        }
        if !payload.executionMode.isEmpty {
            entry["executionMode"] = payload.executionMode
        }
        entry["sandboxEnabled"] = payload.sandboxEnabled
        if payload.contextSize > 0 {
            entry["contextUsed"] = payload.contextUsed
            entry["contextSize"] = payload.contextSize
        }
        if !payload.changedFiles.isEmpty {
            entry["changedFiles"] = payload.changedFiles.prefix(20).map { file in
                [
                    "path": file.path,
                    "editCount": file.editCount,
                    "isCreated": file.isCreated
                ] as [String: Any]
            }
        }
        if !payload.title.isEmpty {
            entry["title"] = String(payload.title.prefix(64))
        }
        entry["status"] = payload.status.rawValue
        entry["focus"] = String(payload.focus.prefix(84))
        entry["lastTool"] = String(payload.lastTool.prefix(40))
        entry["lastError"] = String(payload.lastError.prefix(96))
        entry["updatedAt"] = nowTs
        entry["startedAt"] = payload.startedAt
        entry["waitingBackground"] = false
        if entry["steps"] == nil {
            entry["steps"] = []
        }
        if entry["invocationCount"] == nil {
            entry["invocationCount"] = 1
        }
        if entry["transcriptPath"] == nil {
            let standardTranscript = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(".gemini/antigravity/brain/\(payload.sessionId)/.system_generated/logs/transcript.jsonl")
            if FileManager.default.fileExists(atPath: standardTranscript.path) {
                entry["transcriptPath"] = standardTranscript.path
            } else {
                entry["transcriptPath"] = ""
            }
        }

        sessions[payload.sessionId] = entry

        // Keep 6 most recent sessions (matches agy_status_hook.py MAX_SESSIONS)
        let sorted = sessions.sorted { lhs, rhs in
            let lTs = (lhs.value["updatedAt"] as? NSNumber)?.doubleValue ?? 0
            let rTs = (rhs.value["updatedAt"] as? NSNumber)?.doubleValue ?? 0
            return lTs > rTs
        }
        var trimmedSessions: [String: [String: Any]] = [:]
        for (k, v) in sorted.prefix(6) {
            trimmedSessions[k] = v
        }

        root["sessions"] = trimmedSessions
        root["updatedAt"] = nowTs

        if let alertKind = payload.alertKind, let alertTitle = payload.alertTitle {
            root["latestAlert"] = [
                "id": UUID().uuidString,
                "conversationId": payload.sessionId,
                "kind": alertKind.rawValue,
                "title": alertTitle,
                "subtitle": String((payload.alertSubtitle ?? payload.workspace).prefix(84)),
                "workspace": payload.workspace,
                "timestamp": nowTs
            ] as [String: Any]
        }

        guard let encoded = try? JSONSerialization.data(withJSONObject: root, options: []) else {
            return
        }

        let tmpURL = stateDir.appendingPathComponent("agydesk_status_\(UUID().uuidString).tmp")
        do {
            try encoded.write(to: tmpURL)
            if Darwin.rename(tmpURL.path, stateFile.path) != 0 {
                try? FileManager.default.removeItem(at: tmpURL)
            }
        } catch {
            try? FileManager.default.removeItem(at: tmpURL)
        }
    }
}
