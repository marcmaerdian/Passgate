//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import PassgateWire

/// Talks to `passgate agent` on the Mac through the socket ssh forwards to the server.
public enum AgentClient {
    /// How long to wait for the Mac's answer. The panel times out after 60 s, this leaves room
    /// for a slow connection.
    static let replyTimeout = 75

    /// What came back.
    public enum Result: Equatable {
        /// The Mac answered.
        case reply(WireMessage)
        /// Nobody there: no forward in this login, or a socket of someone else.
        case unreachable
        /// Our own socket file, but nobody listens: left over from a dropped ssh session, and
        /// this login's forward could not replace it.
        case stale
        /// Connected, but no usable answer in time.
        case timedOut
        /// Connected, but the answer was broken.
        case broken(WireError)
    }

    /// The socket ssh creates on the server: `RemoteForward /tmp/passgate-%r.sock …`.
    /// `$PASSGATE_SOCKET` overrides it, for tests and unusual setups.
    public static func defaultSocketPath(user: String?) -> String? {
        if let path = LibC.environment("PASSGATE_SOCKET") { return path }
        return user.map { socketPath(for: $0) }
    }

    /// `/tmp/passgate-<user>.sock`, matching `%r` (remote user) in the ssh config.
    public static func socketPath(for user: String) -> String {
        "/tmp/passgate-\(user).sock"
    }

    /// Sends `request` and waits for the answer.
    public static func exchange(_ request: WireRequest, socketPath path: String) -> Result {
        // /tmp is shared by all users. Only a socket that belongs to us is trusted, otherwise
        // another user could listen there and collect the password.
        guard isOwnSocket(path) else { return .unreachable }

        let descriptor = socket(AF_UNIX, Int32(socketStreamType), 0)
        guard descriptor >= 0 else { return .unreachable }
        defer { close(descriptor) }
        guard connect(descriptor, to: path) else {
            return errno == ECONNREFUSED ? .stale : .unreachable
        }

        var timeout = timeval(tv_sec: replyTimeout, tv_usec: 0)
        setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

        guard let frame = try? WireFormat.encode(.request(request)),
              FileDescriptorIO.writeAll(frame, to: descriptor)
        else { return .unreachable }

        var reply: [UInt8]
        do {
            reply = try FileDescriptorIO.readFrame(from: descriptor)
        } catch .truncated {
            // EAGAIN from SO_RCVTIMEO or the Mac closed without answering.
            return errno == EAGAIN || errno == EWOULDBLOCK ? .timedOut : .broken(.truncated)
        } catch {
            return .broken(error)
        }
        defer { WireFormat.wipe(&reply) }
        do {
            return .reply(try WireFormat.decode(frame: reply))
        } catch {
            return .broken(error)
        }
    }

    /// true if `path` is a socket (not a link) owned by the current user.
    static func isOwnSocket(_ path: String) -> Bool {
        var info = stat()
        guard lstat(path, &info) == 0 else { return false }
        return (info.st_mode & S_IFMT) == S_IFSOCK && info.st_uid == getuid()
    }

    private static func connect(_ descriptor: Int32, to path: String) -> Bool {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return false }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                #if canImport(Darwin)
                Darwin.connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
                #elseif canImport(Musl)
                Musl.connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
                #else
                Glibc.connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
                #endif
            }
        }
        return result == 0
    }

    /// `SOCK_STREAM` is an enum on Glibc and a plain number elsewhere.
    private static var socketStreamType: Int {
        #if canImport(Glibc) && !canImport(Musl)
        Int(SOCK_STREAM.rawValue)
        #else
        Int(SOCK_STREAM)
        #endif
    }
}
