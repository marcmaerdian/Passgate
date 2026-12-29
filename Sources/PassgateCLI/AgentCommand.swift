//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import ArgumentParser
import PassgateAgent

/// `passgate agent`, started by launchd when a server asks for a password.
struct AgentCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "agent",
        abstract: "Answer password requests from servers (started by launchd).",
        discussion: """
            Normally launchd starts this through the LaunchAgent that `passgate setup` writes, \
            and hands over the socket. For a foreground test run, pass --socket.
            """
    )

    @Option(help: "Listen on this socket instead of the one from launchd. Its folder must be mode 0700.")
    var socket: String?

    @Option(help: "Exit after this many seconds without a request (launchd restarts on demand). Default: 30 with launchd, never with --socket.")
    var idleTimeout: Int?

    func run() async throws {
        let listener: AgentService.Listener = socket.map { .path($0) } ?? .launchd
        let idle = idleTimeout ?? (socket == nil ? 30 : nil)
        let result = await AgentService.run(listener: listener, idleTimeout: idle)
        throw ExitCode(result.rawValue)
    }
}
