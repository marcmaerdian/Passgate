//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Foundation
import PassgateCore
import PassgateUI

/// One askpass run, from sudo's prompt to the exit code.
///
/// Both `passgate askpass` and `passgate-askpass` call this, so the flow exists only once.
/// Runs on the main actor because the panel (AppKit) does.
@MainActor
public enum AskpassFlow {
    /// - Parameter prompt: The raw prompt sudo passed as first argument, untrusted.
    /// - Returns: How the run ended. The caller exits with its `rawValue`.
    public static func run(prompt: String?) -> PassgateExit {
        // A crash while the password is in memory must not write it to disk.
        FileDescriptorIO.disableCoreDumps()
        let request = makeRequest(prompt: prompt)

        // Decided before anything touches AppKit, see `SessionProbe`.
        switch PromptChannel.choose(for: SessionProbe.currentSituation()) {
        case .panel:
            // When sudo runs us, our parent is sudo (checked with real sudo in step 7).
            let origin = RequestOrigin.detect(sudoPID: getppid())
            switch PasswordPanel(request: request, origin: origin).run() {
            case .password(let password): return hand(over: password)
            case .cancelled: return .cancelled
            case .timedOut: return .timedOut
            // Only the agent offers saved passwords.
            case .savedPasswordApproved: return .internalError
            }

        case .terminal:
            guard let password = TerminalPasswordReader.read(for: request) else { return .noSession }
            return hand(over: password)

        case .unavailable:
            return .noSession
        }
    }

    /// Writes the password for sudo and turns the outcome into an exit code.
    ///
    /// The password is passed along, never stored in a property, and the process exits right
    /// after, which keeps its lifetime as short as Swift strings allow. Nothing about it, not
    /// even its length, is written anywhere but stdout.
    private static func hand(over password: String) -> PassgateExit {
        PasswordOutput.write(password) ? .success : .internalError
    }

    /// Builds the request: cleaned prompt, user, and which attempt of this sudo it is.
    static func makeRequest(prompt: String?) -> PasswordRequest {
        let attempt = ProcessIdentity.parent().map { AttemptCounter().nextAttempt(for: $0) } ?? 1
        return PasswordRequest(prompt: prompt, currentUser: NSUserName(), attempt: attempt)
    }
}
