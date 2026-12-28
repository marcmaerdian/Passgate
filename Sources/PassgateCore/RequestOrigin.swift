//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. All rights reserved.
//

import Darwin

/// Where a password request comes from: which terminal, which command.
///
/// Purely informational. Both parts are optional and the panel must work without them.
public struct RequestOrigin: Equatable, Sendable {
    public let terminal: KnownTerminal?
    /// The command sudo is about to run, cleaned. Often `nil`: sudo runs as root, and its
    /// command line is usually not readable for a normal user.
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
        let command = ProcessTable.arguments(of: sudoPID).flatMap(SudoCommand.command(from:))
        return RequestOrigin(terminal: findTerminal(above: sudoPID), command: command)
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
