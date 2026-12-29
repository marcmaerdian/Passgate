//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import ArgumentParser
import PassgateAskpass

/// `passgate askpass [prompt]`, the same flow as `passgate-askpass`, for trying it by hand.
struct AskpassCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "askpass",
        abstract: "Ask for a password and print it to stdout.",
        discussion: """
            For sudo, point SUDO_ASKPASS to `passgate-askpass` instead: sudo cannot pass \
            arguments, and that program treats its argument as a prompt, never as an option.
            """
    )

    @Argument(help: "The prompt to show, as sudo passes it.")
    var prompt: String?

    func run() async throws {
        let result = await AskpassFlow.run(prompt: prompt)
        if result != .success {
            StandardError.write(result.message)
        }
        throw ExitCode(result.rawValue)
    }
}
