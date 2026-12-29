//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Foundation

/// The host patterns in the passgate block of `~/.ssh/config`, which `passgate add` and
/// `passgate remove` change one at a time.
public enum ForwardedHosts {
    /// The patterns on the block's `Host` line, in order; empty without a block.
    public static func read(from config: String) -> [String] {
        guard let body = MarkedBlock.body(of: config) else { return [] }
        for line in body {
            let words = line.split(whereSeparator: \.isWhitespace).map(String.init)
            if words.first?.lowercased() == "host" { return Array(words.dropFirst()) }
        }
        return []
    }

    /// `hosts` with `host` at the end, unless it is already there.
    public static func adding(_ host: String, to hosts: [String]) -> [String] {
        hosts.contains(host) ? hosts : hosts + [host]
    }

    /// `hosts` without `host`.
    public static func removing(_ host: String, from hosts: [String]) -> [String] {
        hosts.filter { $0 != host }
    }
}

/// The aligned "what will change" lines `passgate add` and `remove` show before asking.
public enum ChangePlan {
    public struct Row: Equatable, Sendable {
        public let place: String
        public let change: String

        public init(_ place: String, _ change: String) {
            self.place = place
            self.change = change
        }
    }

    /// One heading line, then the rows indented with the change texts aligned.
    public static func section(_ heading: String, _ rows: [Row]) -> String {
        let width = rows.map(\.place.count).max() ?? 0
        let lines = rows.map { row in
            "  " + row.place + String(repeating: " ", count: width - row.place.count + 2) + row.change
        }
        return ([heading] + lines).joined(separator: "\n")
    }

    /// Whether an answer to "Continue? [y/N]" means yes. Anything else, also nothing, is no.
    public static func isYes(_ answer: String?) -> Bool {
        guard let answer = answer?.trimmingCharacters(in: .whitespaces).lowercased() else { return false }
        return answer == "y" || answer == "yes"
    }
}

/// What `passgate add` shows about a server, from one ssh call.
public enum ServerFacts {
    /// The command: architecture, then the distribution's name from `/etc/os-release`.
    public static let command = "uname -m; if [ -r /etc/os-release ]; then . /etc/os-release; echo \"$PRETTY_NAME\"; fi"

    /// `uname -m` and the distribution from the command's output (after any login noise, the
    /// last two lines). The distribution may be missing.
    public static func parse(_ output: String) -> (machine: String, distribution: String?)? {
        let lines = MarkedBlock.lines(of: output).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        for (index, line) in lines.enumerated().reversed() where HelperArchitecture(unameMachine: line) != nil {
            let next = index + 1 < lines.count ? lines[index + 1] : nil
            return (line, next)
        }
        return nil
    }
}
