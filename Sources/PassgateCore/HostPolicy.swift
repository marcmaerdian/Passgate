//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

/// Which hosts are production, read from `~/.config/passgate/hosts`.
///
/// Production hosts get a red badge and frame in the panel, and the "remember" checkbox
/// never starts ticked for them. The file is
/// optional and looks like this:
///
/// ```
/// # Lines starting with # are comments.
/// production prod-* *.prod.example.com
/// production db1
/// ```
///
/// Patterns are matched against both the typed alias and the resolved host name, with `*`
/// (any run of characters) and `?` (one character), case insensitive like ssh.
public struct HostPolicy: Equatable, Sendable {
    public let productionPatterns: [String]

    public init(productionPatterns: [String] = []) {
        self.productionPatterns = productionPatterns
    }

    /// Path relative to the home folder.
    public static let relativePath = ".config/passgate/hosts"

    /// Parses the file. Unknown keywords are ignored, so the format can grow.
    public static func parse(_ text: String) -> HostPolicy {
        var patterns: [String] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let words = line.split(whereSeparator: \.isWhitespace)
            guard let keyword = words.first, !keyword.hasPrefix("#") else { continue }
            if keyword.lowercased() == "production" {
                patterns.append(contentsOf: words.dropFirst().map(String.init))
            }
        }
        return HostPolicy(productionPatterns: patterns)
    }

    public func isProduction(_ host: SSHHost) -> Bool {
        productionPatterns.contains { pattern in
            Self.matches(pattern, host.title) || Self.matches(pattern, host.hostname)
                || Self.matches(pattern, host.destination)
        }
    }

    /// Glob match with `*` and `?`, case insensitive.
    static func matches(_ pattern: String, _ text: String) -> Bool {
        let pattern = Array(pattern.lowercased())
        let text = Array(text.lowercased())
        var p = 0, t = 0
        var starP = -1, starT = 0
        while t < text.count {
            if p < pattern.count && (pattern[p] == "?" || pattern[p] == text[t]) {
                p += 1
                t += 1
            } else if p < pattern.count && pattern[p] == "*" {
                starP = p
                starT = t
                p += 1
            } else if starP >= 0 {
                // Let the last star swallow one more character and retry.
                p = starP + 1
                starT += 1
                t = starT
            } else {
                return false
            }
        }
        while p < pattern.count && pattern[p] == "*" { p += 1 }
        return p == pattern.count
    }
}
