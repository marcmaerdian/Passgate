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

/// What `passgate add` and `remove` learn about a server, from one ssh call that changes
/// nothing. Each fact is a `pg-<name>=<value>` line, so login noise around it does no harm.
public struct ServerFacts: Equatable, Sendable {
    /// `uname -m`.
    public let machine: String
    public let distribution: String?
    /// `StreamLocalBindUnlink yes` is set (in the main file or any drop-in).
    public let replacesStaleSockets: Bool
    /// sshd reads `/etc/ssh/sshd_config.d`, so Passgate's drop-in would count.
    public let readsDropIns: Bool
    /// Passgate's own drop-in is there.
    public let hasPassgateDropIn: Bool

    public init(machine: String, distribution: String?, replacesStaleSockets: Bool, readsDropIns: Bool, hasPassgateDropIn: Bool) {
        self.machine = machine
        self.distribution = distribution
        self.replacesStaleSockets = replacesStaleSockets
        self.readsDropIns = readsDropIns
        self.hasPassgateDropIn = hasPassgateDropIn
    }

    public var architecture: HelperArchitecture? { HelperArchitecture(unameMachine: machine) }

    /// Reads only world-readable files; no root needed.
    public static let command = [
        #"echo "pg-arch=$(uname -m)""#,
        #"if [ -r /etc/os-release ]; then . /etc/os-release; echo "pg-os=$PRETTY_NAME"; fi"#,
        #"if cat /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf 2>/dev/null | grep -qiE '^[[:space:]]*StreamLocalBindUnlink[[:space:]]+yes'; then echo pg-unlink=yes; fi"#,
        #"if grep -qiE '^[[:space:]]*Include[[:space:]].*sshd_config\.d' /etc/ssh/sshd_config 2>/dev/null; then echo pg-dropins=yes; fi"#,
        "if [ -f \(SSHDDropIn.path) ]; then echo pg-ours=yes; fi",
    ].joined(separator: "; ")

    public static func parse(_ output: String) -> ServerFacts? {
        var values: [String: String] = [:]
        for line in MarkedBlock.lines(of: output) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("pg-"), let equals = trimmed.firstIndex(of: "=") else { continue }
            let name = String(trimmed[trimmed.index(trimmed.startIndex, offsetBy: 3)..<equals])
            values[name] = String(trimmed[trimmed.index(after: equals)...])
        }
        guard let machine = values["arch"], !machine.isEmpty else { return nil }
        return ServerFacts(
            machine: machine,
            distribution: values["os"].flatMap { $0.isEmpty ? nil : $0 },
            replacesStaleSockets: values["unlink"] == "yes",
            readsDropIns: values["dropins"] == "yes",
            hasPassgateDropIn: values["ours"] == "yes"
        )
    }
}

/// `/etc/ssh/sshd_config.d/passgate.conf`: lets a new login replace the socket a dropped ssh
/// session left on the server. Without it, sudo asks in the terminal until the file is gone.
public enum SSHDDropIn {
    public static let path = "/etc/ssh/sshd_config.d/passgate.conf"

    /// Run as root on the server: writes the file, lets sshd check the whole configuration,
    /// then reloads it. A configuration sshd rejects is taken back.
    public static var installScript: String {
        """
        set -e
        mkdir -p /etc/ssh/sshd_config.d
        printf '%s\\n' '# Added by Passgate: a new login may replace a socket left by a dropped ssh session.' 'StreamLocalBindUnlink yes' > \(path)
        chmod 644 \(path)
        if ! /usr/sbin/sshd -t; then rm -f \(path); echo 'sshd rejected the configuration, nothing changed' >&2; exit 1; fi
        systemctl reload ssh 2>/dev/null || systemctl reload sshd
        """
    }

    public static var removeScript: String {
        """
        set -e
        rm -f \(path)
        systemctl reload ssh 2>/dev/null || systemctl reload sshd
        """
    }

    /// `sudo sh -c '<script>'` as one remote command line.
    public static func sudoCommand(_ script: String) -> String {
        "sudo sh -c " + shellQuoted(script)
    }

    static func shellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }
}
