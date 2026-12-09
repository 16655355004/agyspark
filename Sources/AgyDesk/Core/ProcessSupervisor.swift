import Darwin
import Foundation

/// Centralized child-process supervisor that tracks every spawned `agy` subprocess
/// and guarantees zero zombie processes remain on turn cancellation, sandbox restart,
/// or application termination.
final class ProcessSupervisor: @unchecked Sendable {
    static let shared = ProcessSupervisor()

    private let lock = NSLock()
    private var processes: [Int32: Process] = [:]

    private init() {}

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
            _ = Darwin.kill(pid, SIGTERM)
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

    /// Synchronous cleanup invoked on `applicationWillTerminate` and POSIX signals.
    func terminateAllSync() {
        lock.lock()
        let snapshot = Array(processes.values)
        processes.removeAll()
        lock.unlock()

        for proc in snapshot where proc.isRunning {
            proc.terminate()
            let pid = proc.processIdentifier
            if pid > 0 {
                _ = Darwin.kill(pid, SIGTERM)
            }
        }

        let deadline = Date().addingTimeInterval(1.0)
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
        env.removeValue(forKey: "ANTIGRAVITY_CONVERSATION_ID")
        env["NO_COLOR"] = "1"
        return env
    }
}
