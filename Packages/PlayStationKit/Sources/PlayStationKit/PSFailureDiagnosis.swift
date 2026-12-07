// PSFailureDiagnosis.swift
// Reads the PlayStation engine's log trail and recognises failures that have a known meaning,
// so the failure screen can say what happened and what to do instead of showing an engine code.
import Foundation

struct PSFailureDiagnosis: Equatable {
    let title: String
    let summary: String
    let steps: [String]

    /// The console accepted the pairing but would not sign the profile in for Remote Play.
    ///
    /// What it looks like in the trail: the control channel connects, the console answers the
    /// login with a state other than "success" (0x2 in every report seen), no session id follows,
    /// and the video ports stay closed ("Connection refused"). The engine then carries on with a
    /// made-up session id and fails about fifteen seconds later with an unrelated-looking error.
    ///
    /// - Parameter requireRefusedPort: also require the closed-port line. Used to stop early while
    ///   still connecting, where the extra evidence matters; after the session has already failed
    ///   the first two signs are enough.
    static func consoleRefusedLogin(in log: [String], consoleName: String, requireRefusedPort: Bool) -> PSFailureDiagnosis? {
        let noSessionId = log.contains { $0.contains("Ctrl did not receive session id") }
        guard noSessionId else { return nil }
        let loginState = log.first { $0.contains("Ctrl received Login message with state:") }
        if requireRefusedPort {
            guard loginState != nil, log.contains(where: { $0.contains("Connection refused") }) else { return nil }
        }
        let code = loginState?.components(separatedBy: "state:").last?
            .trimmingCharacters(in: .whitespaces)
            .components(separatedBy: " ").first
        let codeNote = code.map { " (login state \($0))" } ?? ""
        return PSFailureDiagnosis(
            title: "\(consoleName) turned down Remote Play",
            summary: "Anyroom reached the console and the pairing was accepted, but the console didn't sign your profile in\(codeNote), so it never started the video.",
            steps: [
                "On the PS5 itself, get to the home screen as your own profile. Finish any profile picker, update or agreement screen first.",
                "Close Remote Play on any other device (the PS Remote Play app, a PlayStation Portal).",
                "Still stuck? Restart the PS5 from its power menu, then try again.",
            ]
        )
    }
}
