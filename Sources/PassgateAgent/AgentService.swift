//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Darwin
import Foundation
import PassgateAskpass
import PassgateCore
import PassgateUI

/// `passgate agent`: answers password requests from servers.
///
/// launchd holds the socket and starts the agent when `passgate-remote` on a server connects
/// through the ssh `RemoteForward`. The agent handles one request at a time (each panel waits
/// for the user anyway), and exits after a quiet period; launchd starts it again on demand.
@MainActor
public enum AgentService {
    /// How long a request may take to arrive after connecting.
    static let requestReadTimeout: Int = 5

    /// Where the sockets come from.
    public enum Listener: Sendable {
        /// Socket activation from the LaunchAgent plist.
        case launchd
        /// A socket created by the agent itself, for a foreground test run.
        case path(String)
    }

    /// - Parameter idleTimeout: Seconds without a request until the agent exits; `nil` waits forever.
    public static func run(listener: Listener, idleTimeout: Int?) -> PassgateExit {
        // A closed connection must give an error on write, not kill the agent.
        signal(SIGPIPE, SIG_IGN)
        FileDescriptorIO.disableCoreDumps()

        let sockets: [Int32]
        do {
            switch listener {
            case .launchd: sockets = try AgentSockets.fromLaunchd()
            case .path(let path): sockets = [try AgentSockets.listen(at: path)]
            }
        } catch {
            log(error.description)
            return .internalError
        }
        defer {
            if case .path(let path) = listener { unlink(path) }
        }

        let policy = loadPolicy()
        var polled = sockets.map { pollfd(fd: $0, events: Int16(POLLIN), revents: 0) }
        let timeout = idleTimeout.map { Int32($0 * 1000) } ?? -1

        while true {
            let ready = poll(&polled, nfds_t(polled.count), timeout)
            if ready == 0 { return .success }  // quiet for long enough
            if ready < 0 {
                if errno == EINTR { continue }
                log("poll failed: \(String(cString: strerror(errno)))")
                return .internalError
            }
            for index in polled.indices where polled[index].revents & Int16(POLLIN) != 0 {
                let connection = accept(polled[index].fd, nil, nil)
                guard connection >= 0 else { continue }  // EAGAIN on a non-blocking socket
                handle(connection, policy: policy)
            }
        }
    }

    /// One exchange: read the request, show the panel, send the answer, close.
    static func handle(_ connection: Int32, policy: HostPolicy) {
        defer { close(connection) }

        // The socket folder is private already; this is the second lock on the door.
        guard SSHPeer.peerUID(of: connection) == getuid() else {
            log("rejected a connection from another user")
            return
        }
        setReceiveTimeout(connection, seconds: requestReadTimeout)

        let wireRequest: WireRequest
        do {
            let frame = try FileDescriptorIO.readFrame(from: connection)
            guard case .request(let request) = try WireFormat.decode(frame: frame) else {
                reply(.declined(.internalError), on: connection)
                return
            }
            wireRequest = request
        } catch .unsupportedVersion(let version) {
            log("request with protocol version \(version), this agent speaks \(WireFormat.version)")
            reply(.declined(.protocolMismatch), on: connection)
            return
        } catch {
            log("unreadable request (\(error))")
            reply(.declined(.internalError), on: connection)
            return
        }

        // Without a screen (logged out, other user on the console) the server asks in its terminal.
        guard SessionProbe.hasGraphicalSession() else {
            reply(.declined(.noSession), on: connection)
            return
        }

        // Determined on the Mac, never taken from the request.
        let origin = SSHPeer.peerPID(of: connection).map(SSHPeer.origin(ofPeer:)) ?? .notSSH(executable: nil)
        let display = RemoteDisplay.make(origin: origin, serverName: wireRequest.serverName, policy: policy)

        // From the server, display only, cleaned like a local prompt.
        let request = PasswordRequest(
            prompt: wireRequest.prompt,
            currentUser: wireRequest.user.flatMap(PromptSanitizer.sanitize) ?? "unknown user",
            attempt: wireRequest.attempt
        )
        let command = wireRequest.command.flatMap(PromptSanitizer.sanitize)
        let panel = PasswordPanel(
            request: request,
            origin: RequestOrigin(terminal: nil, command: command),
            remote: display
        )

        switch panel.run() {
        case .password(let password):
            var bytes = Array(password.utf8)
            defer { WireFormat.wipe(&bytes) }
            reply(.password(bytes), on: connection)
            log("\(display.hostTitle): password handed over")
        case .cancelled:
            reply(.declined(.cancelled), on: connection)
            log("\(display.hostTitle): cancelled")
        case .timedOut:
            reply(.declined(.timedOut), on: connection)
            log("\(display.hostTitle): timed out")
        }
    }

    private static func reply(_ message: WireMessage, on connection: Int32) {
        guard var frame = try? WireFormat.encode(message) else { return }
        defer { WireFormat.wipe(&frame) }
        if !FileDescriptorIO.writeAll(frame, to: connection) {
            log("the server closed the connection before the answer")
        }
    }

    private static func setReceiveTimeout(_ socket: Int32, seconds: Int) {
        var time = timeval(tv_sec: seconds, tv_usec: 0)
        setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &time, socklen_t(MemoryLayout<timeval>.size))
    }

    /// `~/.config/passgate/hosts`, empty policy if the file is missing.
    static func loadPolicy() -> HostPolicy {
        let file = FileManager.default.homeDirectoryForCurrentUser.appending(path: HostPolicy.relativePath)
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return HostPolicy() }
        return HostPolicy.parse(text)
    }

    /// Goes to stderr, which the LaunchAgent sends to a log file. Host and outcome only,
    /// never a password or anything about it.
    private static func log(_ message: String) {
        StandardError.write("agent: \(message)")
    }
}
