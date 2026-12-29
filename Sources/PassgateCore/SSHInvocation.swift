//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

/// What an `ssh` command line connects to, read from its arguments.
///
/// The agent reads the arguments of the ssh process on the Mac that carries a request. That
/// process belongs to the user and runs on the Mac, so unlike anything the server sends, its
/// arguments can be trusted to say which host the request comes from.
public struct SSHInvocation: Equatable, Sendable {
    /// The destination as typed: an alias from `~/.ssh/config`, `host`, `user@host` or an
    /// `ssh://` URI.
    public let destination: String
    /// The options that change how the destination resolves (`-F`, `-l`, `-p`, `-o`, `-J`, `-P`),
    /// in their original order. Passed on to `ssh -G`, so it resolves exactly like the session.
    public let resolveOptions: [String]

    public init(destination: String, resolveOptions: [String]) {
        self.destination = destination
        self.resolveOptions = resolveOptions
    }

    /// ssh options that take a value, from the synopsis in `ssh(1)`.
    static let optionsWithValue: Set<Character> = [
        "B", "b", "c", "D", "E", "e", "F", "I", "i", "J", "L", "l", "m", "O", "o", "P", "p", "Q", "R", "S", "W", "w",
    ]

    /// Of those, the ones that can change hostname, user or port.
    static let resolveRelevant: Set<Character> = ["F", "l", "p", "o", "J", "P"]

    /// Parses `argv` of an ssh process, `argv[0]` first.
    /// - Returns: `nil` if there is no destination, for example `ssh -V` or `ssh -O check host`
    ///   style calls that would be cut off before it.
    public static func parse(arguments: [String]) -> SSHInvocation? {
        var resolveOptions: [String] = []
        var index = 1  // skip argv[0]

        while index < arguments.count {
            let argument = arguments[index]
            if argument == "--" {
                index += 1
                break
            }
            // The first word that is not an option is the destination (getopt stops there).
            guard argument.hasPrefix("-"), argument.count > 1 else { break }

            // Flags can be grouped (`-tA`), the last one may take a value (`-tp22` or `-tp 22`).
            var flags = Substring(argument.dropFirst())
            while let flag = flags.first {
                flags = flags.dropFirst()
                guard optionsWithValue.contains(flag) else { continue }

                let value: String
                if !flags.isEmpty {
                    value = String(flags)
                } else {
                    index += 1
                    guard index < arguments.count else { return nil }
                    value = arguments[index]
                }
                if resolveRelevant.contains(flag) {
                    resolveOptions.append("-\(flag)")
                    resolveOptions.append(value)
                }
                flags = ""
            }
            index += 1
        }

        guard index < arguments.count, !arguments[index].isEmpty else { return nil }
        return SSHInvocation(destination: arguments[index], resolveOptions: resolveOptions)
    }

    /// Arguments for `ssh -G`: same config and options, same destination, no connection.
    public var configDumpArguments: [String] {
        ["-G"] + resolveOptions + ["--", destination]
    }
}
