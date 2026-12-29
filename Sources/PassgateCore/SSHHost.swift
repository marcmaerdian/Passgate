//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

/// A host as the Mac's ssh resolves it: the alias that was typed, and what `ssh -G` makes of it.
public struct SSHHost: Equatable, Sendable {
    /// What was typed after `ssh`, for example `web` or `jane@web.example.com`.
    public let destination: String
    /// The real host name after `~/.ssh/config`, for example `web.example.com`.
    public let hostname: String
    public let user: String?
    public let port: Int?

    public init(destination: String, hostname: String, user: String?, port: Int?) {
        self.destination = destination
        self.hostname = hostname
        self.user = user
        self.port = port
    }

    /// Short name for the big line in the panel: the alias without a user part.
    public var title: String {
        if destination.hasPrefix("ssh://") {
            return hostname
        }
        let afterUser = destination.split(separator: "@", omittingEmptySubsequences: false).last.map(String.init)
        return afterUser.flatMap { $0.isEmpty ? nil : $0 } ?? hostname
    }

    /// `jane@web.example.com`, plus the port when it is not 22.
    public var detail: String {
        var text = user.map { "\($0)@\(hostname)" } ?? hostname
        if let port, port != 22 {
            text += " port \(port)"
        }
        return text
    }

    /// Reads the output of `ssh -G <destination>`: one `key value` pair per line, keys in
    /// lower case. Only `hostname`, `user` and `port` are needed.
    /// - Returns: `nil` without a `hostname` line.
    public static func parseConfigDump(_ text: String, destination: String) -> SSHHost? {
        var values: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: " ", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let key = parts[0].lowercased()
            // First value wins, like in ssh itself.
            if values[key] == nil {
                values[key] = String(parts[1])
            }
        }
        guard let hostname = values["hostname"], !hostname.isEmpty else { return nil }
        return SSHHost(
            destination: destination,
            hostname: hostname,
            user: values["user"],
            port: values["port"].flatMap { Int($0) }
        )
    }
}
