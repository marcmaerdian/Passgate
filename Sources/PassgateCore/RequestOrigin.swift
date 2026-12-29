//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Darwin

/// Where a password request comes from: which terminal, which command.
///
/// Purely informational. Both parts are optional and the panel must work without them.
public struct RequestOrigin: Equatable, Sendable {
    public let terminal: KnownTerminal?
    /// sudo's full command line as typed, for example `sudo -A -k whoami`, cleaned like the
    /// prompt. `nil` if it cannot be read.
    public let command: String?

    /// Safety limit for walking up the process tree.
    static let maxDepth = 32

    public init(terminal: KnownTerminal?, command: String?) {
        self.terminal = terminal
        self.command = command
    }

    /// Looks around sudo: its command line, and up the tree for a known terminal.
    /// Typical chain in Terminal: passgate → sudo → zsh → login → Terminal.
    /// - Parameter sudoPID: Usually `getppid()` of `passgate askpass`.
    public static func detect(sudoPID: pid_t) -> RequestOrigin {
        RequestOrigin(terminal: findTerminal(above: sudoPID), command: commandLine(of: sudoPID))
    }

    /// sudo runs setuid root, so the kernel does not hand its arguments to us. The direct way
    /// is tried first anyway; the fallback asks `/bin/ps`, which is setuid root itself.
    private static func commandLine(of pid: pid_t) -> String? {
        let raw = ProcessTable.arguments(of: pid)?.joined(separator: " ")
            ?? ProcessTable.commandLineViaPS(of: pid)
        // Comes from outside just like the prompt, so it is cleaned the same way.
        return raw.flatMap(PromptSanitizer.sanitize)
    }

    private static func findTerminal(above pid: pid_t) -> KnownTerminal? {
        var current = pid
        for _ in 0..<maxDepth {
            // PID 1 is launchd, the root of the tree: no terminal above it.
            guard current > 1, let parent = ProcessTable.parentPID(of: current) else { return nil }
            if let path = ProcessTable.executablePath(of: parent),
               let terminal = KnownTerminal(executablePath: path) {
                return terminal
            }
            current = parent
        }
        return nil
    }
}
