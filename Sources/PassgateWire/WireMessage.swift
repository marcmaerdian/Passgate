//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

/// What `passgate-remote` (server) and `passgate agent` (Mac) send each other.
///
/// One connection carries exactly one exchange: the server sends a `.request`, the Mac answers
/// with `.password` or `.declined`, then both sides close.
public enum WireMessage: Equatable, Sendable {
    /// Server → Mac: sudo on the server needs a password.
    case request(WireRequest)
    /// Mac → server: the password, as raw UTF-8 bytes without a line break.
    ///
    /// Bytes instead of a `String`, so the helper can wipe its copy after handing it to sudo.
    case password([UInt8])
    /// Mac → server: no password. Carries the exit code the helper should end with, for example
    /// `.cancelled` or `.timedOut`. `.noSession` means the Mac cannot show a panel right now,
    /// and the helper falls back to asking in the server's terminal.
    case declined(PassgateExit)
}

/// A password request from a server.
///
/// **Everything in here comes from the server and is untrusted.** The Mac only displays it,
/// marked as "from the server", and never uses it to decide which host is asking: that is
/// determined on the Mac from the ssh connection the request arrives on.
public struct WireRequest: Equatable, Sendable {
    /// Longest text field that is sent, in UTF-8 bytes. Longer text is cut at a character
    /// boundary, so a long command line can never push a frame over the size limit.
    public static let maxTextBytes = 4096

    /// sudo's prompt, for example `[sudo] password for jane: `.
    public let prompt: String?
    /// The user on the server who runs sudo.
    public let user: String?
    /// The command line of sudo on the server, for example `sudo -A systemctl restart nginx`.
    public let command: String?
    /// The server's own name for itself (`uname -n`). Shown small, never trusted.
    public let serverName: String?
    /// 1 for the first try, 2 and up after a wrong password. Counted on the server.
    public let attempt: Int

    public init(prompt: String?, user: String?, command: String?, serverName: String?, attempt: Int) {
        self.prompt = prompt.map(Self.clamp)
        self.user = user.map(Self.clamp)
        self.command = command.map(Self.clamp)
        self.serverName = serverName.map(Self.clamp)
        self.attempt = min(max(1, attempt), Int(UInt16.max))
    }

    /// Cuts `text` to at most `maxTextBytes` UTF-8 bytes without splitting a character.
    static func clamp(_ text: String) -> String {
        guard text.utf8.count > maxTextBytes else { return text }
        var result = ""
        var used = 0
        for character in text {
            let size = character.utf8.count
            guard used + size <= maxTextBytes else { break }
            result.append(character)
            used += size
        }
        return result
    }
}
