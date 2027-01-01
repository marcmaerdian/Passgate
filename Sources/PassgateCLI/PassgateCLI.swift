//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import ArgumentParser

/// `passgate`, the root command. Shows help and version, the work happens in subcommands.
@main
struct PassgateCLI: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "passgate",
        abstract: "Answer terminal password prompts with AutoFill from the Passwords app.",
        version: "0.1.7",
        subcommands: [AddCommand.self, RemoveCommand.self, RememberedCommand.self, ForgetCommand.self, AskpassCommand.self, AgentCommand.self, SetupCommand.self, RemoteCommand.self]
    )
}
