//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. All rights reserved.
//

import Foundation
import PassgateCore

/// One askpass run, from sudo's prompt to the exit code.
///
/// Both `passgate askpass` and `passgate-askpass` call this, so the flow exists only once.
/// Runs on the main actor because the panel (AppKit) will.
@MainActor
public enum AskpassFlow {
    /// - Parameter prompt: The raw prompt sudo passed as first argument, untrusted.
    /// - Returns: How the run ended. The caller exits with its `rawValue`.
    public static func run(prompt: String?) -> PassgateExit {
        let sudoPID = getppid()
        let request = makeRequest(prompt: prompt)

        // Decided before anything touches AppKit, see `SessionProbe`.
        switch PromptChannel.choose(for: SessionProbe.currentSituation()) {
        case .panel:
            // Step 9 replaces this with the panel.
            let origin = RequestOrigin.detect(sudoPID: sudoPID)
            report(request, origin, sudoPID: sudoPID)
            StandardError.write("panel not built yet, cancelling")
            return .cancelled

        case .terminal:
            guard let password = TerminalPasswordReader.read(for: request) else { return .noSession }
            return hand(over: password)

        case .unavailable:
            return .noSession
        }
    }

    /// Writes the password for sudo and turns the outcome into an exit code.
    private static func hand(over password: String) -> PassgateExit {
        PasswordOutput.write(password) ? .success : .internalError
    }

    /// Builds the request: cleaned prompt, user, and which attempt of this sudo it is.
    static func makeRequest(prompt: String?) -> PasswordRequest {
        let attempt = ProcessIdentity.parent().map { AttemptCounter().nextAttempt(for: $0) } ?? 1
        return PasswordRequest(prompt: prompt, currentUser: NSUserName(), attempt: attempt)
    }

    /// Temporary, for checking the real sudo call by hand. Removed in step 10: stderr will
    /// then only carry the exit message.
    private static func report(_ request: PasswordRequest, _ origin: RequestOrigin, sudoPID: pid_t) {
        let parentPath = ProcessIdentity.parentExecutablePath() ?? "unknown"
        StandardError.write("parent \(sudoPID) \(parentPath)")
        StandardError.write("attempt \(request.attempt) for \(request.user)")
        StandardError.write("prompt \(request.promptText ?? "none")")
        StandardError.write("terminal \(origin.terminal?.displayName ?? "none")")
        StandardError.write("command \(origin.command ?? "none")")
    }
}
