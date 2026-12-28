//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. All rights reserved.
//

/// Finds the command sudo is about to run in sudo's own command line.
///
/// `sudo -A -u root brew upgrade` shows as `brew upgrade`: sudo's options are skipped,
/// including the values some of them take.
enum SudoCommand {
    /// Short options that take a value, either attached (`-uroot`) or as the next argument.
    static let shortOptionsWithValue: Set<Character> = ["C", "D", "g", "h", "p", "R", "r", "t", "T", "U", "u"]

    /// Long options that take a value, either as `--user=root` or as the next argument.
    static let longOptionsWithValue: Set<String> = [
        "--chdir", "--chroot", "--close-from", "--command-timeout", "--group", "--host",
        "--other-user", "--prompt", "--role", "--type", "--user",
    ]

    /// - Parameter arguments: sudo's full command line, `argv[0]` first.
    /// - Returns: The cleaned command, or `nil` if there is none (for example `sudo -v`
    ///   or `sudo -s`).
    static func command(from arguments: [String]) -> String? {
        var remaining = arguments.dropFirst()[...]

        while let argument = remaining.first {
            if argument == "--" {
                remaining = remaining.dropFirst()
                break
            }
            guard argument.hasPrefix("-"), argument.count > 1 else { break }
            remaining = remaining.dropFirst()

            if argument.hasPrefix("--") {
                if !argument.contains("="), longOptionsWithValue.contains(argument) {
                    remaining = remaining.dropFirst()
                }
            } else if takesSeparateValue(argument) {
                remaining = remaining.dropFirst()
            }
        }

        guard !remaining.isEmpty else { return nil }
        // The command line comes from outside just like the prompt, so it is cleaned the same way.
        return PromptSanitizer.sanitize(remaining.joined(separator: " "))
    }

    /// For a cluster like `-Au`, true if an option in it takes a value and nothing follows it
    /// inside the cluster, so the value is the next argument.
    private static func takesSeparateValue(_ cluster: String) -> Bool {
        let letters = cluster.dropFirst()
        for (offset, letter) in letters.enumerated() where shortOptionsWithValue.contains(letter) {
            return offset == letters.count - 1
        }
        return false
    }
}
