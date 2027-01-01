//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Foundation

/// The contents `passgate setup` and `passgate remote install` write. Pure text, so every line
/// is covered by tests; the commands only decide where it goes.
public enum SetupFiles {
    /// The home folder: the account's, or `$PASSGATE_HOME` so tests can run `setup` for real in a
    /// temporary folder. (`FileManager` ignores `$HOME`.)
    public static func home(environment: [String: String]) -> URL {
        if let override = environment["PASSGATE_HOME"], !override.isEmpty {
            return URL(filePath: override, directoryHint: .isDirectory)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    /// A linked config (dotfiles) is edited where it lives, never replaced by a plain file.
    public static func followingLink(_ file: URL) -> URL {
        let isLink = (try? file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
        return isLink ? file.resolvingSymlinksInPath() : file
    }

    /// launchd label of the agent, also the plist's file name.
    public static let agentLabel = "de.marcmaerdian.passgate.agent"

    /// Folder for the agent socket, relative to home. Created with mode 0700.
    public static let socketFolder = ".passgate"
    public static let socketName = "agent.sock"

    /// Where the helper lives on a server, relative to the remote home.
    public static let remoteHelperPath = ".local/bin/passgate-remote"

    /// The LaunchAgent: launchd owns the socket and starts `passgate agent` when someone
    /// connects (socket activation). Paths must be absolute, launchd does not expand `~`.
    /// Same content as `Support/LaunchAgent.plist.template`, which a test keeps in step.
    ///
    /// - Parameters:
    ///   - program: Absolute path of the `passgate` binary.
    ///   - socketPath: Absolute path of the agent socket.
    ///   - logPath: Absolute path for stderr of the agent (host and outcome only).
    public static func launchAgentPlist(program: String, socketPath: String, logPath: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>\(xmlEscaped(agentLabel))</string>
            <key>ProgramArguments</key>
            <array>
                <string>\(xmlEscaped(program))</string>
                <string>agent</string>
            </array>
            <key>Sockets</key>
            <dict>
                <key>Listeners</key>
                <dict>
                    <key>SockPathName</key>
                    <string>\(xmlEscaped(socketPath))</string>
                    <key>SockPathMode</key>
                    <integer>384</integer>
                </dict>
            </dict>
            <key>LimitLoadToSessionType</key>
            <string>Aqua</string>
            <key>ProcessType</key>
            <string>Interactive</string>
            <key>StandardErrorPath</key>
            <string>\(xmlEscaped(logPath))</string>
        </dict>
        </plist>

        """
    }

    /// The body of the marked block in `~/.ssh/config`.
    ///
    /// Only for the hosts given, never `Host *`: a forward to hosts like a git server would fail
    /// there on every connection. `%r` is the remote user, so the path on the server is
    /// `/tmp/passgate-<user>.sock`, where `passgate-remote` looks for it.
    public static func sshConfigBlock(hosts: [String], macSocketPath: String) -> String {
        """
        # Added by Passgate. Remove a host with `passgate remove <host>`.
        Host \(hosts.joined(separator: " "))
            RemoteForward /tmp/passgate-%r.sock \(sshQuoted(macSocketPath))
        """
    }

    /// The body of the marked block in the server's `~/.bashrc` / `~/.zshrc`. Only active
    /// while the helper exists, so deleting the binary is enough to switch Passgate off.
    public static let remoteShellBlock = """
        # Added by Passgate. Remove with `passgate remove <host>` on your Mac.
        if [ -x "$HOME/\(remoteHelperPath)" ]; then
            export SUDO_ASKPASS="$HOME/\(remoteHelperPath)"
            alias sudo='sudo -A'
        fi
        """

    /// The one root step on a server, for when `passgate add` did not do it.
    public static let sshdConfigHint = """
        # On the server, once, as root (`passgate add` offers to do it): let a new login replace
        # a socket left over from a dropped connection. Without it, sudo asks in the terminal.
        echo 'StreamLocalBindUnlink yes' | sudo tee /etc/ssh/sshd_config.d/passgate.conf
        sudo systemctl reload ssh || sudo systemctl reload sshd
        """

    /// Escapes the five XML special characters.
    static func xmlEscaped(_ text: String) -> String {
        var result = ""
        for character in text {
            switch character {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "'": result += "&apos;"
            default: result.append(character)
            }
        }
        return result
    }

    /// ssh_config accepts double quotes around arguments with spaces.
    static func sshQuoted(_ path: String) -> String {
        path.contains(" ") ? "\"\(path)\"" : path
    }
}

/// Which helper binary fits a server, from its `uname -m`.
public enum HelperArchitecture: String, CaseIterable, Sendable {
    case x86_64
    case aarch64

    public init?(unameMachine: String) {
        switch MarkedBlock.trimmed(unameMachine) {
        case "x86_64", "amd64": self = .x86_64
        case "aarch64", "arm64": self = .aarch64
        default: return nil
        }
    }

    /// File name in the helper folder, as `Scripts/build-remote.sh` writes it.
    public var fileName: String { "passgate-remote-linux-\(rawValue)" }
}

/// Reads `sha256sum` output on the server.
public enum ChecksumLine {
    /// The hash from a line like `<hex>  <path>`, `nil` if it is not one.
    public static func sha256(_ line: String) -> String? {
        guard let first = line.split(whereSeparator: \.isWhitespace).first else { return nil }
        let hash = first.lowercased()
        guard hash.count == 64, hash.allSatisfy(\.isHexDigit) else { return nil }
        return hash
    }
}
