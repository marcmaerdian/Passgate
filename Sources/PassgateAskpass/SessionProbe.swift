//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import CoreGraphics
import Darwin
import Foundation
import PassgateCore

/// Collects the facts `PromptChannel.choose(for:)` decides on.
///
/// Must run before anything touches AppKit: without a window server, `NSApplication.shared`
/// aborts the whole process instead of returning an error.
public enum SessionProbe {
    public static func currentSituation() -> PromptChannel.Situation {
        let environment = ProcessInfo.processInfo.environment
        return PromptChannel.Situation(
            hasGraphicalSession: hasGraphicalSession(),
            isRemote: environment["SSH_CONNECTION"] != nil || environment["SSH_TTY"] != nil,
            prefersTerminal: environment["PASSGATE_TERMINAL"] == "1",
            hasTerminal: hasTerminal()
        )
    }

    /// True if this process belongs to a GUI session that is on screen right now.
    /// `CGSessionCopyCurrentDictionary` returns nil outside a GUI session, for example over ssh.
    /// "On console" is false when the session sits in the background after fast user switching.
    public static func hasGraphicalSession() -> Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return session[kCGSessionOnConsoleKey] as? Bool ?? false
    }

    /// True if there is a controlling terminal to ask in.
    private static func hasTerminal() -> Bool {
        let descriptor = open("/dev/tty", O_RDWR | O_NOCTTY)
        guard descriptor >= 0 else { return false }
        close(descriptor)
        return true
    }
}
