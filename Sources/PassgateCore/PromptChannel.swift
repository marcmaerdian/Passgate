//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

/// Where the password is asked for.
public enum PromptChannel: Equatable, Sendable {
    /// The panel on screen.
    case panel
    /// A prompt in the terminal, without echo.
    case terminal
    /// Nobody to ask: no screen and no terminal.
    case unavailable

    /// What the decision is based on. Collected by the caller, so the rule itself is testable.
    public struct Situation: Equatable, Sendable {
        /// A logged-in GUI session that is currently on the screen.
        public var hasGraphicalSession: Bool
        /// Started over ssh (`SSH_CONNECTION` or `SSH_TTY` set).
        public var isRemote: Bool
        /// `PASSGATE_TERMINAL=1`: ask in the terminal even if a panel could be shown.
        public var prefersTerminal: Bool
        /// `/dev/tty` can be opened.
        public var hasTerminal: Bool

        public init(hasGraphicalSession: Bool, isRemote: Bool, prefersTerminal: Bool, hasTerminal: Bool) {
            self.hasGraphicalSession = hasGraphicalSession
            self.isRemote = isRemote
            self.prefersTerminal = prefersTerminal
            self.hasTerminal = hasTerminal
        }
    }

    /// The panel only when someone sits in front of this screen. Over ssh the person typing is
    /// somewhere else, even if a GUI session happens to be open, so the terminal is asked.
    /// Without a terminal either, nobody can be asked, and waiting would only hang sudo.
    public static func choose(for situation: Situation) -> PromptChannel {
        let panelPossible = situation.hasGraphicalSession && !situation.isRemote
        if panelPossible && !situation.prefersTerminal {
            return .panel
        }
        return situation.hasTerminal ? .terminal : .unavailable
    }
}
