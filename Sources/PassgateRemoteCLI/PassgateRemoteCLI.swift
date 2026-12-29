//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import PassgateRemote

/// `passgate-remote`, the program SUDO_ASKPASS points to on a server.
///
/// Like `passgate-askpass`, deliberately without Argument Parser: the only argument is sudo's
/// prompt and must never be read as an option (`sudo -p --version`).
@main
enum PassgateRemoteCLI {
    static func main() {
        let prompt = CommandLine.arguments.dropFirst().first
        let result = RemoteFlow.run(prompt: prompt)
        if result != .success {
            RemoteFlow.message(result.message)
        }
        exit(result.rawValue)
    }
}
