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
import Synchronization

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
        let answer = ask(request: request, command: command, display: display, origin: origin)
        switch answer {
        case .password(var bytes, let how):
            defer { WireFormat.wipe(&bytes) }
            reply(.password(bytes), on: connection)
            log("\(display.hostTitle): \(how)")
        case .declined(let reason):
            reply(.declined(reason), on: connection)
            log("\(display.hostTitle): \(reason == .timedOut ? "timed out" : "cancelled")")
        }
    }

    enum Answer {
        case password([UInt8], how: String)
        case declined(PassgateExit)
    }

    /// The panel, with Touch ID for a saved password and the "remember" checkbox.
    static func ask(request: PasswordRequest, command: String?, display: RemoteDisplay, origin: RemoteOrigin) -> Answer {
        // Only for a host the Mac itself identified, with a known login.
        var key: RememberKey?
        if case .ssh(let host) = origin, display.isVerified { key = RememberKey(host) }
        let store = RememberStore(
            directory: RememberStore.defaultDirectory(environment: ProcessInfo.processInfo.environment),
            sealer: SecureEnclaveSealer()
        )
        let canRemember = key != nil && SecureEnclaveSealer.isAvailable
        let plan = RememberPlan.make(
            record: key.flatMap(store.record(for:)),
            attempt: request.attempt,
            isProduction: display.isProduction,
            canRemember: canRemember,
            hostTitle: display.hostTitle,
            now: Date()
        )
        if let key {
            store.apply(plan.change, for: key)
            if plan.change == .delete, plan.notice == .savedRejected {
                log("\(display.hostTitle): saved password rejected by sudo, removed")
            }
        }

        var notice = plan.notice.map(Self.panelNotice)
        var offer = plan.offer.map { RememberChoice(label: $0.label, startsChecked: $0.startsChecked) }
        var useTouchID = plan.ask == .touchID
        while true {
            let gate = TouchIDGate()
            let approvalBox = ApprovalBox()
            let saved: SavedPasswordAsk? = useTouchID ? SavedPasswordAsk(
                reason: "send the saved password to \(display.hostTitle)\(display.isProduction ? " (production)" : "")",
                unlock: { reason, done in
                    gate.ask(reason: reason) { answer in
                        guard case .approved(let approval) = answer else { return done(.notApproved) }
                        approvalBox.set(approval)
                        done(.approved)
                    }
                },
                cancel: { gate.cancel() },
                rememberInstead: RememberChoice(label: "Remember the new password · Touch ID", startsChecked: !display.isProduction)
            ) : nil

            let panel = PasswordPanel(
                request: request,
                origin: RequestOrigin(terminal: nil, command: command),
                remote: display,
                notice: notice,
                remember: offer,
                saved: saved
            )
            switch panel.run() {
            case .password(let password):
                let bytes = Array(password.utf8)
                if let key, panel.rememberChecked {
                    do {
                        try store.save(bytes, for: key, alias: display.hostTitle, now: Date())
                        return .password(bytes, how: "password handed over, remembered once sudo takes it")
                    } catch {
                        log("\(display.hostTitle): could not remember the password (\(error))")
                    }
                }
                return .password(bytes, how: "password handed over")
            case .savedPasswordApproved:
                guard let key, let approval = approvalBox.approval else { return .declined(.internalError) }
                do {
                    let bytes = try store.open(for: key, approval: approval, now: Date())
                    return .password(bytes, how: "saved password handed over after Touch ID")
                } catch {
                    // Fingerprints changed, or the file is broken: it will never open again.
                    store.delete(key)
                    log("\(display.hostTitle): saved password could not be opened, removed")
                    notice = .savedUnusable
                    offer = RememberChoice(label: "Remember the new password · Touch ID", startsChecked: !display.isProduction)
                    useTouchID = false
                }
            case .cancelled:
                return .declined(.cancelled)
            case .timedOut:
                return .declined(.timedOut)
            }
        }
    }

    private static func panelNotice(_ notice: RememberPlan.Notice) -> PanelNotice {
        switch notice {
        case .wrongPassword: .wrongPassword
        case .savedRejected: .savedRejected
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

/// Carries the Touch ID approval from the system dialog's reply (any thread) to the store.
final class ApprovalBox: Sendable {
    private let lock = Mutex<TouchIDApproval?>(nil)

    func set(_ approval: TouchIDApproval) { lock.withLock { $0 = approval } }
    var approval: TouchIDApproval? { lock.withLock { $0 } }
}
