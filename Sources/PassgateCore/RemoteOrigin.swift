//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

/// Who is asking, as far as the Mac can tell, for a request that arrived on the agent socket.
public enum RemoteOrigin: Equatable, Sendable {
    /// An ssh process on the Mac carries the request, and its destination resolved.
    case ssh(SSHHost)
    /// An ssh process carries it, but the destination could not be resolved.
    case sshUnresolved(destination: String?)
    /// Something other than ssh connected to the socket, for example a local test client.
    case notSSH(executable: String?)
}

/// What the panel shows for a request from a server. Built here, so the rules are testable.
///
/// The host line comes from the Mac (trusted). User, command and server name come from the
/// server and are marked as such.
public struct RemoteDisplay: Equatable, Sendable {
    /// Big line: the host the Mac's ssh connects to.
    public let hostTitle: String
    /// Small line under it: user, host name, port, or a warning why the host is unknown.
    public let hostDetail: String
    /// false when the Mac could not tell which host is asking.
    public let isVerified: Bool
    public let isProduction: Bool
    /// The server's own name for itself, only shown when it differs from the host title.
    public let serverClaim: String?

    public init(hostTitle: String, hostDetail: String, isVerified: Bool, isProduction: Bool, serverClaim: String?) {
        self.hostTitle = hostTitle
        self.hostDetail = hostDetail
        self.isVerified = isVerified
        self.isProduction = isProduction
        self.serverClaim = serverClaim
    }

    /// - Parameters:
    ///   - serverName: `uname -n` as sent by the server, untrusted and possibly empty.
    public static func make(origin: RemoteOrigin, serverName: String?, policy: HostPolicy) -> RemoteDisplay {
        let claim = serverName.flatMap(PromptSanitizer.sanitize)
        switch origin {
        case .ssh(let host):
            let shortName = host.hostname.split(separator: ".").first.map(String.init) ?? host.hostname
            let differs = claim.map { name in
                ![host.title, host.hostname, shortName].contains { sameName(name, $0) }
            } ?? false
            return RemoteDisplay(
                hostTitle: PromptSanitizer.sanitize(host.title) ?? host.hostname,
                hostDetail: PromptSanitizer.sanitize(host.detail) ?? "",
                isVerified: true,
                isProduction: policy.isProduction(host),
                serverClaim: differs ? claim : nil
            )
        case .sshUnresolved(let destination):
            return RemoteDisplay(
                hostTitle: destination.flatMap(PromptSanitizer.sanitize) ?? "Unknown host",
                hostDetail: "ssh config could not be resolved",
                isVerified: false,
                isProduction: false,
                serverClaim: claim
            )
        case .notSSH(let executable):
            return RemoteDisplay(
                hostTitle: "Unknown sender",
                hostDetail: "Not sent through ssh: " + (executable.flatMap(PromptSanitizer.sanitize) ?? "unknown program"),
                isVerified: false,
                isProduction: false,
                serverClaim: claim
            )
        }
    }

    /// Host names compare case insensitive, like in DNS and ssh.
    static func sameName(_ a: String, _ b: String) -> Bool {
        a.lowercased() == b.lowercased()
    }
}
