// StreamDebugLogging.swift
// Defines stream debug logging for the Streaming / Diagnostics surface.
//

import OSLog
import StratixCore

// MARK: - Stream Debug Logging Helpers
//
// Shared by StreamView and WebRTCVideoSurfaceView.
// Single definition here; both files import it from the same module.

func streamDebugLogsEnabled() -> Bool {
    SettingsStore.snapshotDiagnostics().verboseLogs
}

func streamLog(_ message: @autoclosure () -> String, force: Bool = false) {
    guard force || streamDebugLogsEnabled() else { return }
    print(message())
}

// MARK: - On-screen failure details

/// Reads this app's own recent stream log lines so a failed connection can show *why* on screen
/// (the TV has no console to read). Only messages logged with public privacy show their values.
enum StreamFailureDetails {
    /// The last `limit` stream-related warnings/errors (and milestones) since `since`.
    static func recentLines(since: Date, limit: Int = 14) -> [String] {
        guard let store = try? OSLogStore(scope: .currentProcessIdentifier) else {
            return ["(log unavailable)"]
        }
        let position = store.position(date: since)
        guard let entries = try? store.getEntries(at: position) else { return [] }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        var lines: [String] = []
        for case let entry as OSLogEntryLog in entries {
            guard entry.subsystem.hasPrefix("com.stratix") else { continue }
            let message = entry.composedMessage
            let interesting = entry.level == .error || entry.level == .fault || entry.level == .notice
                || message.localizedCaseInsensitiveContains("fail")
                || message.localizedCaseInsensitiveContains("error")
                || message.localizedCaseInsensitiveContains("reconnect")
                || message.localizedCaseInsensitiveContains("state")
                || message.localizedCaseInsensitiveContains("ICE")
            guard interesting else { continue }
            lines.append("\(formatter.string(from: entry.date)) \(entry.category): \(message)")
        }
        return Array(lines.suffix(limit))
    }
}
