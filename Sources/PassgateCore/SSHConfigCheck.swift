//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Foundation

/// Checks after `passgate setup` whether ssh really forwards the agent for a host pattern.
///
/// The marked block only adds `RemoteForward` lines; whether ssh uses them depends on the rest of
/// the config (`ClearAllForwardings yes` earlier wins, for example). So the answer comes from
/// `ssh -G` itself, the same way ssh reads the config when connecting.
public enum SSHConfigCheck {
    public enum Finding: Equatable, Sendable {
        /// `ssh -G` shows no Passgate forward for this pattern.
        case noForward(pattern: String, example: String)
        /// No config gives this name a `HostName`: probably a typo, or not an alias at all.
        case unknownHost(pattern: String)

        public var message: String {
            switch self {
            case let .noForward(pattern, example):
                return "ssh does not forward the agent for --host \(pattern) (checked as `ssh -G \(example)`). "
                    + "Look for ClearAllForwardings or another rule earlier in ~/.ssh/config."
            case let .unknownHost(pattern):
                return "No Host entry gives \(pattern) a HostName, so `ssh \(pattern)` connects to the name as typed. "
                    + "Check the spelling; ssh matches what you type, not the HostName."
            }
        }
    }

    /// A name that the pattern matches, to ask `ssh -G` about: `web*` → `webx`.
    public static func example(for pattern: String) -> String {
        String(pattern.map { $0 == "*" || $0 == "?" ? "x" : $0 })
    }

    public static func isWildcard(_ pattern: String) -> Bool {
        pattern.contains("*") || pattern.contains("?")
    }

    /// Whether an `ssh -G` dump contains a `RemoteForward` to the agent socket.
    public static func forwardsAgent(dump: String, macSocketPath: String) -> Bool {
        MarkedBlock.lines(of: dump).contains { line in
            let words = line.split(separator: " ", omittingEmptySubsequences: true)
            return words.first?.lowercased() == "remoteforward" && words.last.map(String.init) == macSocketPath
        }
    }

    /// The findings for one pattern, from the `ssh -G` dump of its example name.
    public static func findings(pattern: String, dump: String, macSocketPath: String) -> [Finding] {
        let name = example(for: pattern)
        var result: [Finding] = []
        if !forwardsAgent(dump: dump, macSocketPath: macSocketPath) {
            result.append(.noForward(pattern: pattern, example: name))
        }
        if !isWildcard(pattern), SSHHost.parseConfigDump(dump, destination: name)?.hostname.lowercased() == name.lowercased() {
            result.append(.unknownHost(pattern: pattern))
        }
        return result
    }

    /// Runs `ssh -G -F <config> -- <name>`; nil if ssh fails.
    public static func configDump(name: String, configFile: URL, ssh: String = "/usr/bin/ssh") -> String? {
        let process = Process()
        process.executableURL = URL(filePath: ssh)
        process.arguments = ["-G", "-F", configFile.path(percentEncoded: false), "--", name]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}
