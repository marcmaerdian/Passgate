//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Darwin
import PassgateAskpass

/// `passgate-askpass`, the program SUDO_ASKPASS points to.
///
/// Deliberately without Argument Parser: sudo passes its prompt as the only argument, and that
/// text comes from outside (`sudo -p`). A prompt like `--version` must stay a prompt and must
/// not print a version with exit code 0, which sudo would then read as the password.
@main
enum PassgateAskpassCLI {
    @MainActor
    static func main() {
        let prompt = CommandLine.arguments.dropFirst().first
        let result = AskpassFlow.run(prompt: prompt)
        if result != .success {
            StandardError.write(result.message)
        }
        exit(result.rawValue)
    }
}
